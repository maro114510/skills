#!/usr/bin/env bash
# oe watch
#
# The watcher oe start leaves for one agent: runs the agent, stops it at the time limit, and records its end
# however it exits, as docs/design/orchestrate-epic.md Agent process says. Only oe start runs it.
#
# Usage
#
#   oe-watch.sh <owner/repo> <issue-number> <start-time> <start-id> <worktree> <harness> <run-record>
#
# - oe start runs it in a process session of its own, from the shared checkout, with stdout and stderr appended to the run log.
# - The prompt is the file prompt in the run record. The agent runs in the worktree, in a process group of its own,
#   with the harness's non-interactive command from agent_command in oe-config.sh and the prompt as its last argument.
# - The agent gets none of the session's harness variables, because it is a harness session of its own and must not
#   pass for the session that started it.
# - The run record names the watcher in watcher and the agent's process group in agent while they run. The watcher
#   removes the record once it is done, so oe start can start the Issue again.
# - The wall clock is read every watch_interval seconds, and the agent is stopped once agent_limit seconds passed
#   since the watcher started, so a host that slept stops it on waking. A termination, interrupt, or hangup signal
#   to the watcher stops the agent at once.
# - Stopping signals the agent's process group to terminate, and kills the group kill_grace seconds later if it still runs.
#   Once the agent itself exits, any process left in its group is stopped the same way, so oe end never removes a
#   worktree a process still uses.
# - oe end runs again every end_retry_interval seconds while it fails, for end_retry_window seconds. Exit 4, a marker
#   that belongs to another start, is final.
# - OE_AGENT_LIMIT, OE_WATCH_INTERVAL, OE_KILL_GRACE, OE_END_RETRY_WINDOW, and OE_END_RETRY_INTERVAL replace those
#   limits for tests.
#
# Each line it writes starts with the UTC time and "oe watch:", so a person tracing a run tells them from the agent's output.
set -uo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"

[[ $# -eq 7 ]] || {
  echo "Usage: oe-watch.sh <owner/repo> <issue-number> <start-time> <start-id> <worktree> <harness> <run-record>" >&2
  exit 2
}
repo="$1" n="$2" at="$3" start_id="$4" worktree="$5" harness="$6" record="$7"
limit="${OE_AGENT_LIMIT:-${agent_limit}}"
interval="${OE_WATCH_INTERVAL:-${watch_interval}}"
grace="${OE_KILL_GRACE:-${kill_grace}}"
retry_window="${OE_END_RETRY_WINDOW:-${end_retry_window}}"
retry_interval="${OE_END_RETRY_INTERVAL:-${end_retry_interval}}"

say() {
  printf '%s oe watch: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"
}

now() {
  date -u +%s
}

echo $$ >"${record}/watcher"
# oe start's own process ID is no longer needed to show the record is live, and a later process could reuse it.
rm -f "${record}/owner"
agent_command "${harness}" || {
  say "unknown harness ${harness}, so no agent runs"
  agent_argv=()
}
prompt="$(<"${record}/prompt")"

apid=""
if ((${#agent_argv[@]} > 0)); then
  # perl makes the agent the leader of a process group of its own before it becomes the harness, so the group
  # holds the agent and every process it starts, and nothing else.
  (
    cd "${worktree}" || exit 1
    for entry in "${harness_variables[@]}"; do unset "${entry%%:*}"; done
    unset CLAUDE_CODE_SESSION_ID CLAUDE_CODE_ENTRYPOINT OPENCODE
    exec perl -e 'setpgrp(0, 0) or die "setpgrp: $!\n"; exec @ARGV or die "exec: $!\n"' "${agent_argv[@]}" "${prompt}"
  ) </dev/null &
  apid=$!
  echo "${apid}" >"${record}/agent"
  say "started the agent with ${agent_argv[*]} in ${worktree} as process ${apid}, start ${start_id}"
fi

# Stops the agent's process group: a termination signal first, then a kill after the grace if any process remains.
stop_agent() {
  local waited=0
  [[ -n "${apid}" ]] || return 0
  kill -TERM -- "-${apid}" 2>/dev/null || return 0
  while kill -0 -- "-${apid}" 2>/dev/null && ((waited < grace * 10)); do
    sleep 0.1
    waited=$((waited + 1))
  done
  kill -KILL -- "-${apid}" 2>/dev/null || true
}

on_signal() {
  say "the watcher was asked to stop, so it stops the agent first"
  stop_agent
}
trap on_signal TERM INT HUP

timer=""
if [[ -n "${apid}" ]]; then
  deadline=$(($(now) + limit))
  # The timer outlives a watcher killed in a way it cannot catch, so it still bounds that watcher's agent, and it
  # ends early once both are gone.
  (
    trap - TERM INT HUP
    while (($(now) < deadline)); do
      kill -0 "$$" 2>/dev/null || kill -0 -- "-${apid}" 2>/dev/null || exit 0
      sleep "${interval}"
    done
    say "stopping the agent at the time limit of ${limit} seconds"
    stop_agent
  ) &
  timer=$!
  # A trapped signal ends wait early, so wait again until the agent itself has exited.
  status=0
  while :; do
    wait "${apid}"
    status=$?
    kill -0 "${apid}" 2>/dev/null || break
  done
  kill "${timer}" 2>/dev/null
  say "the agent exited with status ${status}"
  stop_agent
fi

retry_deadline=$(($(now) + retry_window))
while :; do
  bash "${dir}/oe" end "${repo}" "${n}" "${at}" "${start_id}"
  case $? in
  0)
    say "recorded the end of start ${start_id}"
    break
    ;;
  4)
    say "the working marker of Issue #${n} belongs to another start, so the end of start ${start_id} is not recorded"
    break
    ;;
  *)
    say "cannot record the end of start ${start_id} yet"
    ;;
  esac
  if (($(now) >= retry_deadline)); then
    say "gave up recording the end of start ${start_id} after ${retry_window} seconds, so its marker expires instead"
    break
  fi
  sleep "${retry_interval}"
done

# Removes the record only while it is still this watcher's, so a record a later start made stays.
if [[ "$(cat "${record}/watcher" 2>/dev/null)" == "$$" ]]; then
  rm -rf "${record}"
fi
