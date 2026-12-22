#!/usr/bin/env bats
# Tests for the agent process: oe start runs the agent in the session's harness under a watcher,
# which bounds it, records its end through oe end however it exits, and keeps a run record and a run log on the host.
#
# - testdata/fake-gh.sh stands in for gh, and testdata/fake-agent.sh for claude, opencode, and dsh.
# - The fake agent records what it was given in ${agent}, and FAKE_AGENT_MODE says how it behaves.
# - A bare origin holds main and feat/issue-5, and the shared checkout is a clone of it, so worktrees are real.
# - Each test waits for the watcher to finish, and teardown kills whatever a failed test left running.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

load testdata/watch-helpers

# Prints the PATH $1 with every directory that holds a claude, opencode, or dsh replaced by a directory under $2
# that links everything in it except those, so a launch that skips a harness it cannot execute never reaches a real one.
without_harnesses() {
  local dir entry out="" count=0
  while IFS= read -r -d : dir; do
    # Pin relative and empty entries before the watcher changes directories.
    [[ "${dir}" = /* ]] || dir="${PWD}/${dir:-.}"
    if [ -d "${dir}" ] && { [ -e "${dir}/claude" ] || [ -e "${dir}/opencode" ] || [ -e "${dir}/dsh" ] ||
      [ -L "${dir}/claude" ] || [ -L "${dir}/opencode" ] || [ -L "${dir}/dsh" ]; }; then
      count=$((count + 1))
      mkdir -p "$2/${count}"
      for entry in "${dir}"/*; do
        case "${entry##*/}" in claude | opencode | dsh) ;; *) ln -s "${entry}" "$2/${count}/" ;; esac
      done
      dir="$2/${count}"
    fi
    out="${out:+${out}:}${dir}"
  done < <(printf '%s:' "$1")
  printf '%s' "${out}"
}

setup_file() {
  export OE_TEST_PATH
  OE_TEST_PATH="$(without_harnesses "${PATH}" "${BATS_FILE_TMPDIR}/path")"
}

setup() {
  bats_require_minimum_version 1.5.0
  export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache"
  export OE_STATE_DIR="${BATS_TEST_TMPDIR}/state"
  oe="${BATS_TEST_DIRNAME}/oe"
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  mkdir -p "${tmp}/bin"
  printf '#!/usr/bin/env bash\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' "${BATS_TEST_DIRNAME}" >"${tmp}/bin/gh"
  chmod +x "${tmp}/bin/"*
  export PATH="${tmp}/bin:${OE_TEST_PATH}"
  export OE_GITHUB="${tmp}/github.json"
  # The watcher counts its limit from the marker's start, so the marker takes the real clock unless a test sets it.
  unset OE_NOW
  export GIT_CONFIG_GLOBAL="${tmp}/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  git config --global user.name test
  git config --global user.email test@example.com
  git config --global init.defaultBranch main
  unset OE_WORKTREE_ROOT OE_SESSION_ID CODEX_THREAD_ID
  fake_harness
  agent="${FAKE_AGENT_DIR}"

  git init -q --bare "${tmp}/origin.git"
  git clone -q "${tmp}/origin.git" "${tmp}/seed" 2>/dev/null
  echo base >"${tmp}/seed/README"
  git -C "${tmp}/seed" add README
  git -C "${tmp}/seed" commit -q -m base
  git -C "${tmp}/seed" push -q origin main
  git -C "${tmp}/seed" switch -q -c feat/issue-5
  echo work >"${tmp}/seed/work"
  git -C "${tmp}/seed" add work
  git -C "${tmp}/seed" commit -q -m work
  git -C "${tmp}/seed" push -q origin feat/issue-5

  git clone -q "${tmp}/origin.git" "${tmp}/shared"
  cd "${tmp}/shared" || return 1
  wt="${tmp}/shared-oe/issue-5"
  record="${tmp}/shared-oe/.oe-runs/issue-5"
  skills="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd -P)"
  printf '%s\n' '{"issues": [{"number": 5, "branch": true}]}' >"${OE_GITHUB}"
}

teardown() {
  [ ! -f "${tmp}/bystanders" ] || xargs kill -KILL <"${tmp}/bystanders" 2>/dev/null || true
  stop_watchers
}

# Succeeds once process $1 runs sleep, so the directory it was started in is its working directory.
runs_sleep() {
  [ "$(ps -o comm= -p "$1" 2>/dev/null | sed 's|.*/||')" = sleep ]
}

# Starts a sleep that no agent started, working in directory $1, and prints its process ID.
# With $2 set to tty, it gets a terminal of its own from a parent that waits outside the worktree.
bystander() {
  local pid
  if [ "${2:-}" = tty ]; then
    (cd / && exec python3 -I -c 'import os, pty, sys
pid, fd = pty.fork()
if pid == 0:
    os.chdir(sys.argv[1])
    os.execvp("sleep", ["sleep", "1000"])
open(sys.argv[2], "w").write(str(pid))
os.waitpid(pid, 0)' "$1" "${tmp}/tty-pid") </dev/null >/dev/null 2>&1 3>&- &
    echo $! >>"${tmp}/bystanders"
    eventually 10 test -s "${tmp}/tty-pid" || return 1
    pid="$(cat "${tmp}/tty-pid")"
  else
    (cd "$1" && exec sleep 1000) </dev/null >/dev/null 2>&1 3>&- &
    pid=$!
  fi
  echo "${pid}" >>"${tmp}/bystanders"
  eventually 10 runs_sleep "${pid}" || return 1
  echo "${pid}"
}

# Starts an Owner whose agent waits, runs bystander with $@ while it does, then lets the agent exit, so the
# watcher sweeps the worktree with the bystander running. Prints the bystander's process ID.
sweep_beside() {
  local pid
  FAKE_AGENT_MODE=release CLAUDECODE=1 bash "${oe}" start owner o/r 5 "no PR yet" >/dev/null 2>&1 || return 1
  eventually 10 test -f "${agent}/pid" || return 1
  pid="$(bystander "$@")" || return 1
  touch "${agent}/release"
  eventually 15 watcher_done || return 1
  echo "${pid}"
}

alive() {
  kill -0 "$1" 2>/dev/null
}

gone() {
  ! kill -0 "$1" 2>/dev/null
}

group_gone() {
  ! kill -0 -- "-$1" 2>/dev/null
}

# Prints the start ID of the working marker in Issue 5's body.
marker_start_id() {
  jq -r '.issues[0].body // ""' "${OE_GITHUB}" | sed -n 's/^<!-- oe:working .* start=\([0-9a-f]\{32\}\) -->$/\1/p'
}

# Prints the bodies of Issue 5's comments, one per line, with each line break written as |.
comment_bodies() {
  jq -r '.issues[0].comments // [] | .[].body | gsub("\n"; "|")' "${OE_GITHUB}"
}

end_record() {
  printf '<!-- oe:end -->|<!-- start=%s -->' "$1"
}

# Succeeds when Issue 5's only comment is the end record of start $1, and its fields say the agent ended as $2.
ended_as() {
  local bodies
  bodies="$(comment_bodies)"
  [[ "${bodies}" != *$'\n'* && "${bodies}" == "$(end_record "$1")|"*"|ended=$2|"* ]]
}

run_log() {
  cat "${tmp}/shared-oe/.oe-logs/issue-5-$1.log"
}

# Gives Issue 5 an open pull request at the head of its branch, so a Verifier can start on it.
verifier_issue() {
  local head
  head="$(git -C "${tmp}/seed" rev-parse HEAD)"
  jq -n --arg sha "${head}" '{issues: [{number: 5, branch: true,
    pull_requests: [{number: 15, head_sha: $sha, opened: "07:10", checks: {test: "success"}}]}]}' >"${OE_GITHUB}"
}

@test "with no harness variable set, oe start exits 3, which no retry changes, starts nothing, writes no marker, and leaves no worktree" {
  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 3 ]
  [[ "${stderr}" == *"no harness"* ]]
  [ -z "$(marker_start_id)" ]
  [ ! -e "${wt}" ]
  [ ! -e "${agent}/pid" ]
}

@test "with two harness variables set, oe start exits 3 and starts nothing" {
  CLAUDECODE=1 DSH_SESSION_ID=session-1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 3 ]
  [[ "${stderr}" == *"CLAUDECODE"*"DSH_SESSION_ID"* ]]
  [ -z "$(marker_start_id)" ]
  [ ! -e "${wt}" ]
  [ ! -e "${agent}/pid" ]
}

@test "under Claude Code an Owner runs as claude -p with every permission and the repository's settings in its worktree with the prompt, outside the session's harness" {
  CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=parent run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  eventually 10 watcher_done
  [ "$(cat "${agent}/name")" = claude ]
  [ "$(cat "${agent}/args")" = "-p
--dangerously-skip-permissions" ]
  [ "$(cat "${agent}/cwd")" = "${wt}" ]
  [ "$(cat "${agent}/prompt")" = "Read the SKILL.md at the path below and follow it with the brief below as its arguments.
${skills}/pr-owner/SKILL.md
repo o/r issue 5 base main worktree ${wt} reason no PR yet" ]
  [ -z "$(grep -E '^(CLAUDECODE|CLAUDE_CODE_SESSION_ID)=' "${agent}/env")" ]
}

@test "the agent loses every CLAUDE_CODE_ variable of the session, and keeps those that authenticate or configure Claude Code" {
  # The caller's own Claude Code variables would otherwise reach the agent too.
  for name in $(compgen -v CLAUDE_CODE_); do unset "${name}"; done
  export CLAUDE_CODE_BRIDGE_SESSION_ID=b CLAUDE_CODE_HOST_WORKTREE=/w CLAUDE_CODE_HOST_WORKTREE_FENCE=f
  export CLAUDE_CODE_LAUNCHED_BY_SESSION_IDS=s CLAUDE_CODE_CHILD_NOTES_DIR=/n CLAUDE_CODE_SOMETHING_NEW=x
  export CLAUDE_CODE_OAUTH_TOKEN=t CLAUDE_CODE_USE_BEDROCK=1 CLAUDE_CODE_SKIP_BEDROCK_AUTH=1
  export CLAUDE_CODE_MAX_OUTPUT_TOKENS=8000 CLAUDE_CODE_SUBAGENT_MODEL=m CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  eventually 10 watcher_done
  [ "$(grep -E '^CLAUDE_CODE_' "${agent}/env" | sort)" = "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
CLAUDE_CODE_MAX_OUTPUT_TOKENS=8000
CLAUDE_CODE_OAUTH_TOKEN=t
CLAUDE_CODE_SKIP_BEDROCK_AUTH=1
CLAUDE_CODE_SUBAGENT_MODEL=m
CLAUDE_CODE_USE_BEDROCK=1" ]
}

@test "under OpenCode the agent runs as opencode run" {
  OPENCODE=1 OPENCODE_SESSION_ID=ses-1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  eventually 10 watcher_done
  [ "$(cat "${agent}/name")" = opencode ]
  [ "$(sed -n 1p "${agent}/args")" = "run" ]
  [ -z "$(grep -x -- --patch "${agent}/args")" ]
  [ "$(cat "${agent}/cwd")" = "${wt}" ]
  [ -z "$(grep -E '^(OPENCODE|OPENCODE_SESSION_ID)=' "${agent}/env")" ]
}

@test "under DeepSeek Harness the agent runs as dsh --profile headless with full access, no approval, and its sessions in a store of its own beside its run log" {
  export FAKE_AGENT_MODE=release
  DSH_SESSION_ID=session-1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 10 test -s "${agent}/args"
  [ "$(cat "${agent}/name")" = dsh ]
  # The launcher reads only the flags before its first unknown one, so --patch comes before the app's flags.
  [ "$(sed -n 1,3p "${agent}/args")" = "--profile
headless
--patch" ]
  [ "$(sed -n '5,$p' "${agent}/args")" = "--permission-mode
danger-full-access
--approval-policy
never" ]
  [ "$(cat "$(sed -n 4p "${agent}/args")")" = "- id: session-persistence-jsonl
  name: '@deepseek-ai/dsh-session-persistence-jsonl'
  config:
    root: '${tmp}/shared-oe/.oe-logs/issue-5-${start_id}.sessions'" ]
  [ "$(cat "${agent}/cwd")" = "${wt}" ]
  [ -z "$(grep -E '^DSH_SESSION_ID=' "${agent}/env")" ]
  touch "${agent}/release"
  eventually 10 watcher_done
}

@test "a DeepSeek Harness session store under a worktree root with a single quote in its path is named in the overlay as YAML reads it" {
  export FAKE_AGENT_MODE=release
  export OE_WORKTREE_ROOT="${tmp}/it's-oe"
  DSH_SESSION_ID=session-1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 10 test -s "${agent}/args"
  [ "$(sed -n 4p "$(sed -n 4p "${agent}/args")")" = "    root: '${tmp}/it''s-oe/.oe-logs/issue-5-${start_id}.sessions'" ]
  touch "${agent}/release"
  eventually 10 test ! -e "${OE_WORKTREE_ROOT}/.oe-runs/issue-5"
}

@test "a DeepSeek Harness agent's session store stays after the agent exits and its worktree is removed" {
  DSH_SESSION_ID=session-1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 10 watcher_done
  [ ! -e "${wt}" ]
  [ -d "${tmp}/shared-oe/.oe-logs/issue-5-${start_id}.sessions" ]
}

@test "a DeepSeek Harness start that cannot make its session store writes no marker, starts no agent, and removes its worktree and run record" {
  real_mkdir="$(command -v mkdir)"
  # shellcheck disable=SC2016 # expanded by the stub, not here
  printf '#!/usr/bin/env bash\nfor a; do case "$a" in *.sessions) exit 1 ;; esac; done\nexec "%s" "$@"\n' \
    "${real_mkdir}" >"${tmp}/bin/mkdir"
  chmod +x "${tmp}/bin/mkdir"

  DSH_SESSION_ID=session-1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 1 ]
  [ -z "$(marker_start_id)" ]
  [ ! -e "${wt}" ]
  watcher_done
  [ ! -e "${agent}/pid" ]
}

@test "a Verifier's prompt names pr-verify and the SHA it checks" {
  head="$(git -C "${tmp}/seed" rev-parse HEAD)"
  jq -n --arg sha "${head}" '{issues: [{number: 5, branch: true,
    pull_requests: [{number: 15, head_sha: $sha, opened: "07:10", checks: {test: "success"}}]}]}' >"${OE_GITHUB}"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start verifier o/r 5

  [ "${status}" -eq 0 ]
  eventually 10 watcher_done
  [ "$(cat "${agent}/prompt")" = "Read the SKILL.md at the path below and follow it with the brief below as its arguments.
${skills}/pr-verify/SKILL.md
repo o/r issue 5 sha ${head} base main worktree ${wt}" ]
}

@test "under Claude Code a Verifier runs as claude -p with every permission and only the user's settings" {
  verifier_issue

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start verifier o/r 5

  [ "${status}" -eq 0 ]
  eventually 10 watcher_done
  [ "$(cat "${agent}/name")" = claude ]
  [ "$(cat "${agent}/args")" = "-p
--dangerously-skip-permissions
--setting-sources
user" ]
}

@test "under OpenCode a Verifier runs with the arguments an Owner gets" {
  verifier_issue

  OPENCODE_SESSION_ID=ses-1 run --separate-stderr bash "${oe}" start verifier o/r 5

  [ "${status}" -eq 0 ]
  eventually 10 watcher_done
  [ "$(cat "${agent}/name")" = opencode ]
  [ "$(cat "${agent}/args")" = "run
--standalone
--auto" ]
}

@test "under DeepSeek Harness a Verifier runs with the arguments an Owner gets" {
  verifier_issue
  export FAKE_AGENT_MODE=release

  DSH_SESSION_ID=session-1 run --separate-stderr bash "${oe}" start verifier o/r 5

  [ "${status}" -eq 0 ]
  eventually 10 test -s "${agent}/args"
  [ "$(cat "${agent}/name")" = dsh ]
  [ "$(sed -n 1,3p "${agent}/args")" = "--profile
headless
--patch" ]
  [ "$(sed -n '5,$p' "${agent}/args")" = "--permission-mode
danger-full-access
--approval-policy
never" ]
  touch "${agent}/release"
  eventually 10 watcher_done
}

@test "oe start prints the start and its run log, and returns while the agent still runs" {
  export FAKE_AGENT_MODE=release

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  [ "${output}" = "Started an Owner on Issue #5 with start ${start_id}; its run log is ${tmp}/shared-oe/.oe-logs/issue-5-${start_id}.log" ]
  eventually 10 test -f "${agent}/pid"
  alive "$(cat "${agent}/pid")"
  [ -d "${wt}" ]
  [ -z "$(comment_bodies)" ]
  touch "${agent}/release"
  eventually 10 watcher_done
}

@test "an agent that exits has its end recorded, its worktree removed, and its exit status logged" {
  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 10 watcher_done
  ended_as "${start_id}" exit:0
  [ ! -e "${wt}" ]
  run_log "${start_id}" | grep -q 'the agent exited with status 0'
  run_log "${start_id}" | grep -q 'recorded the end'
}

@test "a slow marker write does not count toward the runtime of an agent that exits immediately" {
  export OE_WATCH_INTERVAL=1 OE_TEST_SCRIPTS="${BATS_TEST_DIRNAME}"
  git config --global skills.lang en
  cat >"${tmp}/bin/gh" <<'SH'
#!/usr/bin/env bash
if [[ "$*" == "api -X PATCH "* ]]; then sleep 4; fi
exec bash "${OE_TEST_SCRIPTS}/testdata/fake-gh.sh" "$@"
SH

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 10 watcher_done
  ended_as "${start_id}" exit:0
  body="$(comment_bodies)"
  marker="$(jq -r '.issues[0].body' "${OE_GITHUB}")"
  at="${marker#* at=}"
  at="${at%% *}"
  [[ "${body}" == *"|at=${at}|"* ]]
  stopped_at="${body#*|stopped=}"
  stopped_at="${stopped_at%%|*}"
  since_marker="$(jq -nr --arg at "${at}" --arg stop "${stopped_at}" '($stop | fromdateiso8601) - ($at | fromdateiso8601)')"
  [ "${since_marker}" -ge 4 ]
  [[ "${body}" =~ Exited\ with\ status\ 0\ after\ ([0-9]+)s\. ]]
  [ "${BASH_REMATCH[1]}" -lt "${since_marker}" ]
}

@test "a harness executable with a missing interpreter ends the start without an agent exit" {
  export OE_WATCH_INTERVAL=1
  printf '#!%s/missing-interpreter\n' "${tmp}" >"${tmp}/bin/claude"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 10 watcher_done
  [ ! -e "${agent}/pid" ]
  ended_as "${start_id}" none
  run_log "${start_id}" | grep -q 'exec:'
}

@test "the PATH filter keeps tools in relative and empty entries reachable after changing directories" {
  mkdir -p "${tmp}/caller/bin" "${tmp}/caller/tools" "${tmp}/watcher/tools"
  touch "${tmp}/caller/bin/claude" "${tmp}/caller/bin/sibling-tool" \
    "${tmp}/caller/tools/relative-tool" "${tmp}/caller/cwd-tool" "${tmp}/watcher/tools/claude"
  chmod +x "${tmp}/caller/bin/"* "${tmp}/caller/tools/relative-tool" \
    "${tmp}/caller/cwd-tool" "${tmp}/watcher/tools/claude"
  filtered_path="$(cd "${tmp}/caller" && without_harnesses 'bin:tools:' "${tmp}/isolated")"

  cd "${tmp}/watcher" || return 1
  PATH="${filtered_path}" command -v sibling-tool
  PATH="${filtered_path}" command -v relative-tool
  PATH="${filtered_path}" command -v cwd-tool
  ! PATH="${filtered_path}" command -v claude
}

@test "a harness on the caller's PATH is never started after one that cannot be executed" {
  export OE_WATCH_INTERVAL=1
  mkdir "${tmp}/caller"
  printf '#!/usr/bin/env bash\ntouch "%s/sentinel"\n' "${tmp}" >"${tmp}/caller/claude"
  chmod +x "${tmp}/caller/claude"
  PATH="${tmp}/bin:$(without_harnesses "${tmp}/caller:${OE_TEST_PATH}" "${tmp}/isolated")"
  printf '#!%s/missing-interpreter\n' "${tmp}" >"${tmp}/bin/claude"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 10 watcher_done
  [ ! -e "${tmp}/sentinel" ]
  ended_as "${start_id}" none
}

@test "an agent that fails or crashes has its end recorded the same way" {
  export FAKE_AGENT_MODE=exit:3

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 10 watcher_done
  ended_as "${start_id}" exit:3
  [ ! -e "${wt}" ]
  run_log "${start_id}" | grep -q 'the agent exited with status 3'
}

@test "an agent still running at the time limit is stopped and its end recorded" {
  export FAKE_AGENT_MODE=hang OE_AGENT_LIMIT=1 OE_WATCH_INTERVAL=1

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 15 watcher_done
  gone "$(cat "${agent}/pid")"
  ended_as "${start_id}" limit
  run_log "${start_id}" | grep -q 'stopping the agent at the time limit'
}

@test "the time limit is read from the wall clock, so a clock that jumps past it stops the agent at the next check" {
  real_date="$(command -v date)"
  printf '#!/usr/bin/env bash\nif [[ "$*" == "-u +%%s" ]]; then cat "%s"; else exec "%s" "$@"; fi\n' \
    "${tmp}/clock" "${real_date}" >"${tmp}/bin/date"
  chmod +x "${tmp}/bin/date"
  echo 1800000000 >"${tmp}/clock"
  export FAKE_AGENT_MODE=hang OE_WATCH_INTERVAL=1
  two_hours=7200

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  eventually 10 test -f "${agent}/pid"
  sleep 2
  alive "$(cat "${agent}/pid")"
  echo $((1800000000 + two_hours)) >"${tmp}/clock"
  eventually 15 watcher_done
  gone "$(cat "${agent}/pid")"
}

@test "an agent that ignores the termination signal is killed after the grace" {
  export FAKE_AGENT_MODE=stubborn OE_AGENT_LIMIT=1 OE_WATCH_INTERVAL=1 OE_KILL_GRACE=1

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 20 watcher_done
  gone "$(cat "${agent}/pid")"
  ended_as "${start_id}" limit
}

@test "stopping an agent stops the processes it started" {
  export FAKE_AGENT_MODE=child OE_AGENT_LIMIT=5 OE_WATCH_INTERVAL=1

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  eventually 10 test -s "${agent}/child"
  eventually 15 watcher_done
  gone "$(cat "${agent}/child")"
}

@test "a watcher asked to stop stops its agent first, then records the end" {
  export FAKE_AGENT_MODE=hang OE_KILL_GRACE=1

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 10 test -s "${record}/agent"
  kill -TERM "$(cat "${record}/watcher")"
  eventually 15 watcher_done
  gone "$(cat "${agent}/pid")"
  ended_as "${start_id}" signal
}

@test "the time limit cannot replace a signal that already began stopping the agent" {
  real_date="$(command -v date)"
  printf '#!/usr/bin/env bash\nif [[ "$*" == "-u +%%s" ]]; then cat "%s"; else exec "%s" "$@"; fi\n' \
    "${tmp}/clock" "${real_date}" >"${tmp}/bin/date"
  chmod +x "${tmp}/bin/date"
  echo 1800000000 >"${tmp}/clock"
  export FAKE_AGENT_MODE=stubborn OE_AGENT_LIMIT=10 OE_WATCH_INTERVAL=0.1 OE_KILL_GRACE=2

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 10 test -s "${agent}/pgid"
  kill -TERM "$(cat "${record}/watcher")"
  eventually 10 grep -q 'the watcher was asked to stop' "${tmp}/shared-oe/.oe-logs/issue-5-${start_id}.log"
  echo 1800000010 >"${tmp}/next-clock"
  mv "${tmp}/next-clock" "${tmp}/clock"

  eventually 15 watcher_done
  gone "$(cat "${agent}/pid")"
  ended_as "${start_id}" signal
}

@test "the agent and its watcher outlive the process group that ran oe start" {
  export FAKE_AGENT_MODE=release
  # The session's shell runs oe start in a process group of its own, which a harness kills when the session stops.
  CLAUDECODE=1 perl -e 'setpgrp(0, 0); exec @ARGV' bash -c "bash '${oe}' start owner o/r 5 'no PR yet' >/dev/null 2>&1; sleep 100" &
  session=$!
  eventually 10 test -f "${agent}/pid"
  kill -KILL -- "-${session}"

  sleep 1
  alive "$(cat "${agent}/pid")"
  start_id="$(marker_start_id)"
  touch "${agent}/release"
  eventually 10 watcher_done
  ended_as "${start_id}" exit:0
}

@test "an end record that fails to write is tried again until it is written" {
  export FAKE_AGENT_MODE=release OE_END_RETRY_INTERVAL=1
  export GH_FAIL_WHILE="${tmp}/outage"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  echo "-X POST" >"${GH_FAIL_WHILE}"
  eventually 10 test -f "${agent}/pid"
  touch "${agent}/release"
  eventually 10 grep -q 'cannot record the end' "${tmp}/shared-oe/.oe-logs/issue-5-${start_id}.log"
  [ -z "$(comment_bodies)" ]
  rm "${GH_FAIL_WHILE}"
  eventually 10 watcher_done
  ended_as "${start_id}" exit:0
  [ ! -e "${wt}" ]
}

@test "a watcher that cannot record the end within the retry window logs it and removes its run record" {
  export OE_END_RETRY_INTERVAL=1 OE_END_RETRY_WINDOW=2
  export GH_FAIL_WHILE="${tmp}/outage"
  echo "-X POST" >"${GH_FAIL_WHILE}"
  # oe start writes the marker with PATCH, which the outage leaves alone.

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 15 watcher_done
  [ -z "$(comment_bodies)" ]
  run_log "${start_id}" | grep -q 'gave up recording the end'
}

@test "oe start starts nothing while an earlier start's watcher runs on this host" {
  export FAKE_AGENT_MODE=release
  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"
  [ "${status}" -eq 0 ]
  first="$(marker_start_id)"
  eventually 10 test -f "${agent}/pid"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 5 ]
  [[ "${stderr}" == *"still runs on this host"* ]]
  [ "$(marker_start_id)" = "${first}" ]
  [ -d "${wt}" ]
  touch "${agent}/release"
  eventually 10 watcher_done
}

@test "a run record whose processes are gone does not block a start" {
  mkdir -p "${record}"
  sleep 0 &
  dead=$!
  wait "${dead}"
  for f in owner watcher agent; do echo "${dead}" >"${record}/${f}"; done

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  eventually 10 watcher_done
  ended_as "$(marker_start_id)" exit:0
}

@test "a watcher killed in a way it cannot catch leaves its agent running, and oe start starts nothing while the agent does" {
  export FAKE_AGENT_MODE=hang
  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"
  [ "${status}" -eq 0 ]
  first="$(marker_start_id)"
  eventually 10 test -s "${record}/agent"
  eventually 10 test -s "${agent}/pid"
  kill -KILL "$(cat "${record}/watcher")"
  sleep 1
  alive "$(cat "${agent}/pid")"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 5 ]
  [ "$(marker_start_id)" = "${first}" ]
  [ -d "${wt}" ]
  [ -z "$(comment_bodies)" ]
}

@test "a watcher killed in a way it cannot catch leaves nothing of itself behind" {
  export FAKE_AGENT_MODE=hang OE_WATCH_INTERVAL=1
  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"
  [ "${status}" -eq 0 ]
  eventually 10 test -s "${record}/agent"
  watcher="$(cat "${record}/watcher")"

  kill -KILL "${watcher}"

  eventually 5 group_gone "${watcher}"
}

@test "a harness whose command is not on PATH makes oe start exit 3 and start nothing" {
  rm "${tmp}/bin/claude"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 3 ]
  [[ "${stderr}" == *"claude is not on PATH"* ]]
  [ -z "$(marker_start_id)" ]
  [ ! -e "${wt}" ]
  watcher_done
}

@test "a start that cannot make its run log writes no marker, starts no agent, and removes its worktree and run record" {
  mkdir -p "${tmp}/shared-oe"
  echo "not a directory" >"${tmp}/shared-oe/.oe-logs"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 1 ]
  [ -z "$(marker_start_id)" ]
  [ ! -e "${wt}" ]
  watcher_done
  [ ! -e "${agent}/pid" ]
}

@test "a process the agent left in a session of its own, working in the worktree, is stopped before the worktree is removed" {
  export FAKE_AGENT_MODE=detached OE_KILL_GRACE=1

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 15 watcher_done
  gone "$(cat "${agent}/child")"
  [ ! -e "${wt}" ]
  ended_as "${start_id}" exit:0
}

@test "oe start starts nothing while an earlier start's watcher is still being launched" {
  export FAKE_AGENT_MODE=release
  real_perl="$(command -v perl)"
  # A perl that takes 12 seconds before it runs the watcher outlasts oe start's wait for the watcher, so oe start
  # exits before the watcher writes its own record.
  printf '#!/usr/bin/env bash\n[[ "$*" != *oe-watch.sh* ]] || sleep 12\nexec "%s" "$@"\n' "${real_perl}" >"${tmp}/bin/perl"
  chmod +x "${tmp}/bin/perl"
  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"
  [ "${status}" -eq 0 ]
  first="$(marker_start_id)"
  rm "${tmp}/bin/perl"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 5 ]
  [ "$(marker_start_id)" = "${first}" ]
  eventually 20 test -f "${agent}/pid"
  touch "${agent}/release"
  eventually 15 watcher_done
}

@test "the agent keeps a GitHub token the session had, and the watcher records its start ID" {
  export FAKE_AGENT_MODE=release
  GH_TOKEN=person-token CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  eventually 10 test -f "${agent}/pid"
  [ "$(cat "${record}/start")" = "$(marker_start_id)" ]
  grep -qx 'GH_TOKEN=person-token' "${agent}/env"
  [ -z "$(grep -E '^OE_BOT_ID=' "${agent}/env")" ]
  touch "${agent}/release"
  eventually 10 watcher_done
}

@test "under OpenCode the agent runs with a private server and every permission not explicitly denied" {
  OPENCODE_SESSION_ID=ses-1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  eventually 10 watcher_done
  [ "$(cat "${agent}/args")" = "run
--standalone
--auto" ]
}

@test "the time limit counts from the marker's start, so time oe start spent before the watcher counts against it" {
  export FAKE_AGENT_MODE=hang OE_WATCH_INTERVAL=1 OE_KILL_GRACE=1
  two_hours=7200
  # The marker's start is 2 hours less 3 seconds ago, as if oe start's own steps had taken that long.
  export OE_NOW=$(($(date -u +%s) - two_hours + 3))

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  eventually 10 test -f "${agent}/pid"
  eventually 15 watcher_done
  gone "$(cat "${agent}/pid")"
  run_log "$(marker_start_id)" | grep -q 'stopping the agent at the time limit'
}

@test "a watcher that exits before it runs makes oe start fail instead of reporting the start" {
  real_perl="$(command -v perl)"
  printf '#!/usr/bin/env bash\n[[ "$*" != *oe-watch.sh* ]] || exit 1\nexec "%s" "$@"\n' "${real_perl}" >"${tmp}/bin/perl"
  chmod +x "${tmp}/bin/perl"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *"the watcher did not start"* ]]
  [ "${output}" = "" ]
  [ ! -e "${wt}" ]
  watcher_done
  [ ! -e "${agent}/pid" ]
}

@test "an oe end that never returns is stopped at the end of the retry window, and the watcher removes its run record" {
  export OE_END_RETRY_INTERVAL=1 OE_END_RETRY_WINDOW=2
  # fake-gh.sh answers a call naming GH_HANG only after 30 seconds, far past the retry window.
  export GH_HANG="-X POST"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 15 watcher_done
  [ -z "$(comment_bodies)" ]
  run_log "${start_id}" | grep -q 'did not return within the retry window'
  run_log "${start_id}" | grep -q 'gave up recording the end'
}

@test "an agent past its time limit before it made its process group is stopped, not left to run without a timer" {
  export FAKE_AGENT_MODE=hang OE_WATCH_INTERVAL=1 OE_KILL_GRACE=1
  # The marker's start is past the time limit, as if the host slept through oe start, so the timer fires at once.
  export OE_NOW=$(($(date -u +%s) - 7300))
  real_perl="$(command -v perl)"
  # A perl that takes 2 seconds before it makes the agent's process group keeps the agent in the watcher's group,
  # and waits outside the worktree, so only the agent's own process ID finds it.
  # shellcheck disable=SC2016 # expanded by the stub, not here
  printf '#!/usr/bin/env bash\nif [[ "$*" == *dangerously* ]]; then d="${PWD}"; cd /; sleep 2; cd "${d}"; fi\nexec "%s" "$@"\n' \
    "${real_perl}" >"${tmp}/bin/perl"
  chmod +x "${tmp}/bin/perl"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  eventually 15 watcher_done
  sleep 3
  [ ! -e "${agent}/pid" ]
  ended_as "${start_id}" none
  run_log "${start_id}" | grep -q 'stopping the agent at the time limit'
}

@test "the sweep leaves alone a process with a terminal working in the worktree" {
  export OE_KILL_GRACE=1

  pid="$(sweep_beside "${wt}" tty)"

  alive "${pid}"
  ended_as "$(marker_start_id)" exit:0
}

@test "the sweep leaves alone a process in a sibling worktree whose path shares the worktree's as a prefix" {
  export OE_KILL_GRACE=1
  mkdir -p "${wt}0"

  pid="$(sweep_beside "${wt}0")"

  alive "${pid}"
  ended_as "$(marker_start_id)" exit:0
}

@test "the sweep leaves alone a process working outside the worktree" {
  export OE_KILL_GRACE=1

  pid="$(sweep_beside "${tmp}")"

  alive "${pid}"
  ended_as "$(marker_start_id)" exit:0
}

@test "a watcher that starts no agent records that none started" {
  start_id=0123456789abcdef0123456789abcdef
  at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  jq -n --arg marker "<!-- oe:working role=owner at=${at} start=${start_id} -->" \
    '{issues: [{number: 5, branch: true, body: $marker}]}' >"${OE_GITHUB}"
  mkdir -p "${record}"
  : >"${record}/prompt"

  run --separate-stderr bash "${BATS_TEST_DIRNAME}/oe-watch.sh" o/r 5 "${at}" "${start_id}" "${wt}" unknown "${record}" "$(date -u +%s)" owner

  [ "${status}" -eq 0 ]
  [ ! -e "${agent}/pid" ]
  ended_as "${start_id}" none
}
