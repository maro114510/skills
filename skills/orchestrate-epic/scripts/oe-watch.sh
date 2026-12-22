#!/usr/bin/env bash
# oe watch
#
# The watcher oe start leaves for one agent: runs the agent, stops it at the time limit, and records its end
# however it exits, as docs/design/orchestrate-epic.md Agent process says. Only oe start runs it.
#
# Usage
#
#   oe-watch.sh <owner/repo> <issue-number> <start-time> <start-id> <worktree> <harness> <run-record> <start-epoch> <role>
#
# - oe start runs it in a process session of its own, from the shared checkout, with stdout and stderr appended to the run log.
# - The prompt is the file prompt in the run record. The agent runs in the worktree, in a process group of its own,
#   with the harness's non-interactive command for the role from agent_command in oe-config.sh and the prompt as its last argument.
# - The agent gets none of the variables a harness sets for the sessions and tools it runs, because it is a harness
#   session of its own and must not pass for the session that started it. It keeps the CLAUDE_CODE_ variables that
#   authenticate or configure Claude Code, and loses every other one.
# - The run record names the watcher in watcher and the agent's process group in agent while they run. The watcher
#   removes the record once it is done, so oe start can start the Issue again.
# - The wall clock is read every watch_interval seconds, and the agent is stopped once agent_limit seconds passed
#   since <start-epoch>, the marker's start, so time oe start spent counts against it, and a host that slept
#   stops it on waking. A termination or hangup signal to the watcher stops the agent at once.
# - Stopping signals the agent's process group, and every process whose working directory is in the worktree, to
#   terminate, and kills those still running kill_grace seconds later. A harness may run a tool command in a process
#   session of its own, out of the agent's group, so the working directory is what finds it. Once the agent itself
#   exits, whatever is left is stopped the same way, so oe end never removes a worktree a process still uses.
#   A process with a terminal, such as a shell a person opened there, is left alone. Finding processes by working
#   directory needs lsof, which oe start requires on PATH.
# - A termination or hangup signal is handled before the record names the watcher, and one that comes before the
#   agent starts keeps it from starting.
# - It tells oe end when the harness launched and stopped, and how the agent ended: its exit status, the first stop
#   the watcher initiated, or that no agent started.
# - oe end runs again every end_retry_interval seconds while it fails, for end_retry_window seconds. Each run is
#   stopped with everything it started once that window has passed, so a GitHub write or a Bot helper that never
#   answers cannot hold the watcher. Exit 4, a marker that belongs to another start or a worktree that no longer
#   belongs to this one, is final.
# - Whether a process still runs is read with kill -0, which a zombie passes, so the host needs a PID 1 that reaps
#   orphans, as systemd and launchd do. Without one, as in a container started without an init, every stop waits
#   the full kill_grace, and the agent of a watcher killed in a way it cannot catch keeps its run record live.
# - OE_AGENT_LIMIT, OE_WATCH_INTERVAL, OE_KILL_GRACE, OE_END_RETRY_WINDOW, and OE_END_RETRY_INTERVAL replace those
#   limits for tests.
#
# Each line it writes starts with the UTC time and "oe watch:", so a person tracing a run tells them from the agent's output.
set -uo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"

[[ $# -eq 9 && "$8" =~ ^[0-9]+$ ]] || {
  echo "Usage: oe-watch.sh <owner/repo> <issue-number> <start-time> <start-id> <worktree> <harness> <run-record> <start-epoch> <role>" >&2
  exit 2
}
repo="$1" n="$2" at="$3" start_id="$4" worktree="$5" harness="$6" record="$7" started="$8" role="$9"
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

agent_command "${harness}" "${role}" || {
  say "unknown harness ${harness}, so no agent runs"
  agent_argv=()
}
# oe start wrote the overlay that moves a DeepSeek Harness agent's sessions to the store beside its run log.
# The dsh launcher reads only the flags before its first unknown one, so the overlay goes before the app's flags.
[[ "${harness}" != dsh ]] ||
  agent_argv=("${agent_argv[@]:0:3}" --patch "${record}/session-store.yml" "${agent_argv[@]:3}")
prompt="$(<"${record}/prompt")"
# lsof names the directory a process works in by its real path, so the worktree is compared by its real path too.
real_worktree="$(cd "${worktree}" 2>/dev/null && pwd -P)" || real_worktree="${worktree}"
apid=""
stopped=""
launched_at=""

# Prints the process IDs whose working directory is the worktree or a directory in it, and that have no terminal.
# A process with a terminal is a person's, such as a shell they opened in the worktree, and is never stopped.
worktree_users() {
  local pid tty
  lsof -a -d cwd -Fpn 2>/dev/null | awk -v wt="${real_worktree}" \
    '/^p/ { pid = substr($0, 2) } /^n/ { n = substr($0, 2); if (n == wt || index(n, wt "/") == 1) print pid }' |
    while read -r pid; do
      tty="$(ps -o tty= -p "${pid}" 2>/dev/null | tr -d ' ')"
      [[ -z "${tty}" || "${tty}" == "?" || "${tty}" == "??" ]] && printf '%s\n' "${pid}"
    done
}

# Succeeds while the agent has started but not yet made its process group, so it still runs in the watcher's.
# The watcher leads its own process session, so its group's ID is its process ID.
agent_ungrouped() {
  [[ -n "${apid}" && "$(ps -o pgid= -p "${apid}" 2>/dev/null | tr -d ' ')" == "$$" ]]
}

# Sends signal $1 to the agent's process group, and to the agent itself while it has not made that group yet.
signal_agent() {
  [[ -n "${apid}" ]] || return 0
  agent_ungrouped && kill -s "$1" "${apid}" 2>/dev/null
  kill -s "$1" -- "-${apid}" 2>/dev/null
  return 0
}

# Succeeds while the agent, its process group, or any process named in $@ still runs.
# The agent is read before its group, so an agent that makes its group between the two reads is still found.
anything_left() {
  local pid
  agent_ungrouped && return 0
  [[ -n "${apid}" ]] && kill -0 -- "-${apid}" 2>/dev/null && return 0
  for pid in "$@"; do kill -0 "${pid}" 2>/dev/null && return 0; done
  return 1
}

# Stops the agent's process group and every process working in the worktree: a termination signal first, then a
# kill after the grace for whatever still runs.
stop_agent() {
  local waited=0 users=() list
  # A command substitution, unlike a process substitution, leaves $! alone, so a stop that runs between starting a
  # process and reading $! never makes $! name the wrong process.
  list="$(worktree_users)"
  read -r -d '' -a users <<<"${list}" || true
  anything_left ${users[@]+"${users[@]}"} || return 0
  ((${#users[@]} == 0)) || say "stopping ${#users[@]} process(es) still working in ${worktree}: ${users[*]}"
  signal_agent TERM
  ((${#users[@]} == 0)) || kill -TERM "${users[@]}" 2>/dev/null
  while anything_left ${users[@]+"${users[@]}"} && ((waited < grace * 10)); do
    sleep 0.1
    waited=$((waited + 1))
  done
  signal_agent KILL
  ((${#users[@]} == 0)) || kill -KILL "${users[@]}" 2>/dev/null
  return 0
}

# Creating the link claims the stop and records its reason at once. If the record cannot be written, still stop.
claim_stop() {
  ln -s "$1" "${record}/stop" 2>/dev/null || [[ ! -L "${record}/stop" ]]
}

on_signal() {
  stopped=1
  claim_stop signal || return 0
  say "the watcher was asked to stop, so it stops the agent first"
  stop_agent
}
# The handler is set before the record names the watcher, so no stop sent to the process the record names is lost.
trap on_signal TERM INT HUP

echo $$ >"${record}/watcher"
# oe start's own process ID is no longer needed to show the record is live, and a later process could reuse it.
rm -f "${record}/owner"

if ((${#agent_argv[@]} > 0)) && [[ -z "${stopped}" ]]; then
  # perl makes the agent the leader of a process group of its own before it becomes the harness, so the group
  # holds the agent and every process it starts, and nothing else.
  (
    cd "${worktree}" || exit 1
    for entry in "${harness_variables[@]}"; do unset "${entry%%:*}"; done
    # Claude Code sets more session variables than any list here would name, so every CLAUDE_CODE_ variable goes
    # except those that authenticate or configure Claude Code, which the agent needs as the session did.
    for name in $(compgen -v CLAUDE_CODE_); do
      case "${name}" in
      CLAUDE_CODE_OAUTH_* | CLAUDE_CODE_API_KEY_* | CLAUDE_CODE_CLIENT_* | CLAUDE_CODE_USE_* | CLAUDE_CODE_SKIP_*_AUTH) ;;
      CLAUDE_CODE_DISABLE_* | CLAUDE_CODE_ENABLE_* | CLAUDE_CODE_MAX_* | CLAUDE_CODE_*_MODEL | CLAUDE_CODE_EFFORT_LEVEL) ;;
      CLAUDE_CODE_SHELL | CLAUDE_CODE_SHELL_PREFIX | CLAUDE_CODE_GIT_BASH_PATH | CLAUDE_CODE_TMPDIR | CLAUDE_CODE_EXTRA_BODY) ;;
      *) unset "${name}" ;;
      esac
    done
    unset CLAUDE_PID OPENCODE AGENT AI_AGENT
    # Capture the time at exec, after setup, and clear it if exec fails. The harness keeps the launcher PID.
    exec perl -MPOSIX=strftime -e '
      my $launch = shift;
      setpgrp(0, 0) or die "setpgrp: $!\n";
      symlink strftime("%Y-%m-%dT%H:%M:%SZ", gmtime), $launch or die "recording launch time: $!\n";
      exec @ARGV or do {
        my $error = "$!";
        unlink $launch;
        die "exec: $error\n";
      };
    ' "${record}/launched" "${agent_argv[@]}" "${prompt}"
  ) </dev/null &
  apid=$!
  echo "${apid}" >"${record}/agent"
  say "launching the agent with ${agent_argv[*]} in ${worktree} as process ${apid}, start ${start_id}"
  # A stop that came while the agent was being started found no agent to stop.
  [[ -z "${stopped}" ]] || stop_agent
elif [[ -n "${stopped}" ]]; then
  say "no agent runs, because the watcher was asked to stop before it started one"
fi

timer=""
if [[ -n "${apid}" ]]; then
  deadline=$((started + limit))
  # The timer ends with its watcher, so a watcher killed in a way it cannot catch leaves no timer behind.
  (
    trap - TERM INT HUP
    while (($(now) < deadline)); do
      kill -0 "$$" 2>/dev/null || exit 0
      sleep "${interval}"
    done
    claim_stop limit || exit 0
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
  stopped_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  kill "${timer}" 2>/dev/null
  if launched_at="$(readlink "${record}/launched")"; then
    say "the agent exited with status ${status}"
    ended="$(readlink "${record}/stop")" || ended="exit:${status}"
  else
    say "the agent did not start (launcher status ${status})"
    ended=none
  fi
  stop_agent
else
  ended=none
  stopped_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
fi

# Runs oe end once in a process group of its own, and stops the group once the retry window has passed, because
# nothing else bounds a GitHub write or a Bot helper, and one that never answers would hold the watcher and its record.
end_once() {
  local pid
  perl -e 'setpgrp(0, 0) or die "setpgrp: $!\n"; exec @ARGV or die "exec: $!\n"' \
    bash "${dir}/oe" end "${repo}" "${n}" "${at}" "${start_id}" "${ended}" "${stopped_at}" "${harness}" "${launched_at}" &
  pid=$!
  while kill -0 "${pid}" 2>/dev/null; do
    if (($(now) >= retry_deadline)); then
      say "oe end for start ${start_id} did not return within the retry window, so it is stopped"
      kill -TERM -- "-${pid}" 2>/dev/null
      sleep 1
      kill -KILL -- "-${pid}" 2>/dev/null
      wait "${pid}" 2>/dev/null
      return 1
    fi
    sleep 0.2
  done
  wait "${pid}"
}

retry_deadline=$(($(now) + retry_window))
while :; do
  end_once
  case $? in
  0)
    say "recorded the end of start ${start_id}"
    break
    ;;
  4)
    say "oe end for start ${start_id} exited 4: the working marker of Issue #${n} belongs to another start, or the worktree no longer belongs to this start, so it is not run again"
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
