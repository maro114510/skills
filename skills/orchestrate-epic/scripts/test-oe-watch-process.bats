#!/usr/bin/env bats
# Tests for oe-watch.sh alone: how it launches, stops, and reports one agent process.
#
# - The watcher and the agent are real processes in groups of their own. testdata/fake-agent.sh stands in for the harness.
# - oe-watch.sh runs from a directory where oe is a stand-in that records what it was called with, so a test sees
#   what the watcher tells oe end. test-oe-watch.bats runs the whole path from oe start to the record on GitHub.
# - The clock is the file ${tmp}/clock, and the watcher's polls hardly sleep, so no test waits for time to pass.
# - The stand-ins are tracked files, because macOS checks an executable for malware the first time it runs, which takes
#   half a second or more for each one a test writes.
# - lsof finds nothing unless a test asks for the real one, so only the process group can stop the agent.
# shellcheck disable=SC2030,SC2031 # Each test changes test_path for itself, in the subshell Bats runs it in.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

load testdata/watch-helpers

start_id=0123456789abcdef0123456789abcdef
at=2027-01-15T08:00:00Z
start_epoch=1800000000
two_hours=7200
system_path=/usr/bin:/bin:/usr/sbin:/sbin

setup_file() {
  mkdir "${BATS_FILE_TMPDIR}/no-lsof"
  ln -s "$(type -P true)" "${BATS_FILE_TMPDIR}/no-lsof/lsof"
  # A harness whose interpreter is missing makes perl try the next one on PATH, which must never be a real one.
  for name in claude opencode dsh; do
    ! PATH="${system_path}" command -v "${name}" >/dev/null || {
      echo "a real ${name} is in a system directory, so these tests could start it" >&2
      return 1
    }
  done
  mkdir "${BATS_FILE_TMPDIR}/harnesses" "${BATS_FILE_TMPDIR}/scripts"
  for name in claude opencode dsh; do
    ln -s "${BATS_TEST_DIRNAME}/testdata/fake-agent.sh" "${BATS_FILE_TMPDIR}/harnesses/${name}"
  done
  ln -s "${BATS_TEST_DIRNAME}/oe-watch.sh" "${BATS_TEST_DIRNAME}/oe-config.sh" "${BATS_FILE_TMPDIR}/scripts/"
  # Fails as oe end does while GitHub is down, for as long as the file outage exists, and never returns while hang does.
  # shellcheck disable=SC2016 # The stand-in expands these, not this suite.
  printf '%s\n' 'echo "$*" >>"${FAKE_OE_DIR}/oe-calls"' '[[ ! -e "${FAKE_OE_DIR}/hang" ]] || exec /bin/sleep 1000' \
    '[[ ! -e "${FAKE_OE_DIR}/outage" ]]' >"${BATS_FILE_TMPDIR}/scripts/oe"
}

setup() {
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  record="${tmp}/shared-oe/.oe-runs/issue-5"
  wt="${tmp}/shared-oe/issue-5"
  log="${tmp}/run.log"
  agent="${tmp}/agent"
  export FAKE_AGENT_DIR="${agent}" FAKE_OE_DIR="${tmp}" FAKE_CLOCK="${tmp}/clock" FAKE_AGENT_MODE=exit:0
  export SHORT_SLEEP=0.001
  unset OE_AGENT_LIMIT OE_KILL_GRACE OE_END_RETRY_WINDOW OE_END_RETRY_INTERVAL SHORT_SLEEPS
  mkdir -p "${record}" "${wt}"
  printf 'the prompt' >"${record}/prompt"
  set_clock "${start_epoch}"
  test_path="${BATS_TEST_DIRNAME}/testdata/watch-bin:${BATS_FILE_TMPDIR}/no-lsof:${BATS_FILE_TMPDIR}/harnesses:${system_path}"
}

teardown() {
  [ ! -s "${tmp}/bystanders" ] || xargs kill -KILL <"${tmp}/bystanders" 2>/dev/null || true
  stop_watchers
}

# Replaces the clock in one step, so the watcher never reads it half written.
set_clock() {
  echo "$1" >"${tmp}/clock.next"
  mv "${tmp}/clock.next" "${tmp}/clock"
}

# Starts the watcher of harness $1, claude by default, and role $2, owner by default, as oe start does, in a process
# session of its own, with only system directories on PATH besides the stand-ins, so no real harness can be reached.
watch() {
  PATH="${test_path}" OE_WATCH_INTERVAL="${interval:-0.02}" \
    perl -MPOSIX -e 'POSIX::setsid() >= 0 or die "setsid: $!\n"; exec @ARGV or die "exec: $!\n"' \
    bash "${BATS_FILE_TMPDIR}/scripts/oe-watch.sh" o/r 5 "${at}" "${start_id}" "${wt}" "${1:-claude}" "${record}" "${start_epoch}" "${2:-owner}" \
    </dev/null >>"${log}" 2>&1 3>&- &
  echo $! >"${record}/watcher"
}

soon() {
  eventually 20 "$@"
}

gone() {
  ! kill -0 "$1" 2>/dev/null
}

group_gone() {
  ! kill -0 -- "-$1" 2>/dev/null
}

# Succeeds once the watcher has read the clock $1 times.
clock_read() {
  [ "$(wc -l <"${tmp}/clock.reads")" -ge "$1" ]
}

# Succeeds when every call of oe was the end of this start, by an agent that ended as $1 and, unless that is none, was launched.
# Both times are the real ones, which the marker's start never is.
told_end() {
  local time='20[0-9-]{8}T[0-9:]{8}Z' launched
  launched="${time}"
  [ "$1" != none ] || launched=""
  [ -s "${tmp}/oe-calls" ] &&
    [ -z "$(grep -vE "^end o/r 5 ${at} ${start_id} $1 ${time} claude ${launched}\$" "${tmp}/oe-calls")" ] &&
    [ "$(grep -c "${at}.*${at}" "${tmp}/oe-calls")" -eq 0 ]
}

@test "each harness runs in the worktree with its non-interactive command, every permission, the prompt last, and no variable of the session's harness" {
  export CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=parent CLAUDE_PID=1 OPENCODE=1 OPENCODE_SESSION_ID=parent DSH_SESSION_ID=parent AGENT=1 AI_AGENT=1
  while IFS='|' read -r harness role args; do
    mkdir -p "${record}"
    printf 'the prompt' >"${record}/prompt"

    watch "${harness}" "${role}"

    soon watcher_done
    [ "$(<"${agent}/name")" = "${harness}" ]
    [ "$(tr '\n' ' ' <"${agent}/args")" = "${args} " ]
    [ "$(<"${agent}/prompt")" = "the prompt" ]
    [ "$(<"${agent}/cwd")" = "${wt}" ]
    [ -z "$(grep -E '^(CLAUDECODE|CLAUDE_CODE_SESSION_ID|CLAUDE_PID|OPENCODE|OPENCODE_SESSION_ID|DSH_SESSION_ID|AGENT|AI_AGENT)=' "${agent}/env")" ]
    rm -r "${agent}"
  done <<ROWS
claude|owner|-p --dangerously-skip-permissions
claude|verifier|-p --dangerously-skip-permissions --setting-sources user
opencode|owner|run --standalone --auto
dsh|owner|--profile headless --patch ${record}/session-store.yml --permission-mode danger-full-access --approval-policy never
ROWS
  [ "$(wc -l <"${tmp}/oe-calls")" -eq 4 ]
}

@test "the agent loses every CLAUDE_CODE_ variable of the session, and keeps those that authenticate or configure Claude Code" {
  # The caller's own Claude Code variables would otherwise reach the agent too.
  for name in $(compgen -v CLAUDE_CODE_); do unset "${name}"; done
  export CLAUDE_CODE_BRIDGE_SESSION_ID=b CLAUDE_CODE_HOST_WORKTREE=/w CLAUDE_CODE_HOST_WORKTREE_FENCE=f
  export CLAUDE_CODE_LAUNCHED_BY_SESSION_IDS=s CLAUDE_CODE_CHILD_NOTES_DIR=/n CLAUDE_CODE_SOMETHING_NEW=x
  export CLAUDE_CODE_OAUTH_TOKEN=t CLAUDE_CODE_USE_BEDROCK=1 CLAUDE_CODE_SKIP_BEDROCK_AUTH=1
  export CLAUDE_CODE_MAX_OUTPUT_TOKENS=8000 CLAUDE_CODE_SUBAGENT_MODEL=m CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1

  watch

  soon watcher_done
  [ "$(grep -E '^CLAUDE_CODE_' "${agent}/env" | sort)" = "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
CLAUDE_CODE_MAX_OUTPUT_TOKENS=8000
CLAUDE_CODE_OAUTH_TOKEN=t
CLAUDE_CODE_SKIP_BEDROCK_AUTH=1
CLAUDE_CODE_SUBAGENT_MODEL=m
CLAUDE_CODE_USE_BEDROCK=1" ]
}

@test "an agent that fails or crashes has its end recorded the same way" {
  export FAKE_AGENT_MODE=exit:3

  watch

  soon watcher_done
  told_end exit:3
  grep -q 'the agent exited with status 3' "${log}"
}

@test "a harness executable with a missing interpreter ends the start without an agent exit" {
  test_path="${BATS_TEST_DIRNAME}/testdata/no-interpreter:${BATS_TEST_DIRNAME}/testdata/watch-bin:${BATS_FILE_TMPDIR}/no-lsof:${system_path}"

  watch

  soon watcher_done
  [ ! -e "${agent}/pid" ]
  told_end none
  grep -q 'exec:' "${log}"
}

@test "a watcher that knows no harness of that name records that no agent started" {
  watch unknown

  soon watcher_done
  [ ! -e "${agent}/pid" ]
  [[ "$(<"${tmp}/oe-calls")" == "end o/r 5 ${at} ${start_id} none "*" unknown " ]] || false
}

@test "an agent runs until the wall clock reaches the time limit, then is stopped and its end recorded" {
  export FAKE_AGENT_MODE=hang

  watch
  soon test -s "${agent}/pid"
  set_clock $((start_epoch + two_hours - 1))
  # A read already under way can still see the old clock, so the second read from here is the first sure to see the new one.
  soon clock_read $(($(wc -l <"${tmp}/clock.reads") + 3))
  kill -0 "$(<"${agent}/pid")"
  [ ! -e "${tmp}/oe-calls" ]
  set_clock $((start_epoch + two_hours))

  soon watcher_done
  gone "$(<"${agent}/pid")"
  told_end limit
  grep -q 'stopping the agent at the time limit' "${log}"
  # 128 and the termination signal, so the agent had the chance to end before the kill.
  grep -q 'the agent exited with status 143' "${log}"
}

@test "an agent that ignores the termination signal is killed after the grace" {
  export FAKE_AGENT_MODE=stubborn OE_KILL_GRACE=1

  watch
  soon test -e "${agent}/stubborn"
  set_clock $((start_epoch + two_hours))

  soon watcher_done
  gone "$(<"${agent}/pid")"
  told_end limit
}

@test "an agent past its time limit before it made its process group is stopped, not left to run without a timer" {
  test_path="${BATS_TEST_DIRNAME}/testdata/held-launch:${test_path}"
  export OE_KILL_GRACE=1
  set_clock $((start_epoch + 7300))

  watch

  soon watcher_done
  held="$(sed -n 's/.* as process \([0-9]*\), start .*/\1/p' "${log}")"
  gone "${held}"
  [ ! -e "${agent}/pid" ]
  told_end none
  grep -q 'stopping the agent at the time limit' "${log}"
}

@test "a watcher asked to stop stops its agent and the processes it started first, then records the end" {
  export FAKE_AGENT_MODE=child

  watch
  soon test -s "${agent}/child"
  kill -TERM "$(<"${record}/watcher")"

  soon watcher_done
  gone "$(<"${agent}/pid")"
  gone "$(<"${agent}/child")"
  told_end signal
}

@test "the time limit cannot replace a signal that already began stopping the agent" {
  # The clock is read several times within the grace, so the limit has its chance.
  export FAKE_AGENT_MODE=stubborn OE_KILL_GRACE=1
  interval=0.01

  watch
  soon test -e "${agent}/stubborn"
  kill -TERM "$(<"${record}/watcher")"
  soon grep -q 'the watcher was asked to stop' "${log}"
  set_clock $((start_epoch + two_hours))

  soon watcher_done
  gone "$(<"${agent}/pid")"
  told_end signal
}

@test "a watcher killed in a way it cannot catch leaves its agent and the record of it, and nothing of itself" {
  export FAKE_AGENT_MODE=hang

  watch
  soon test -s "${record}/agent"
  soon test -s "${agent}/pid"
  watcher="$(<"${record}/watcher")"
  kill -KILL "${watcher}"

  soon group_gone "${watcher}"
  kill -0 "$(<"${agent}/pid")"
  [ "$(<"${record}/agent")" = "$(<"${agent}/pid")" ]
  [ ! -e "${tmp}/oe-calls" ]
}

@test "an end record that fails to write is tried again until it is written" {
  export OE_END_RETRY_INTERVAL=0.1
  touch "${tmp}/outage"

  watch
  soon grep -q 'cannot record the end' "${log}"
  [ -e "${record}" ]
  rm "${tmp}/outage"

  soon watcher_done
  told_end exit:0
  [ "$(wc -l <"${tmp}/oe-calls")" -ge 2 ]
  grep -q 'recorded the end' "${log}"
}

@test "a watcher that cannot record the end within the retry window logs it and removes its run record" {
  # The clock can pass the window while oe end runs, which the watcher then stops with a second before the kill.
  export OE_END_RETRY_INTERVAL=0.1 SHORT_SLEEPS="0.1 0.2 1"
  five_minutes=300
  touch "${tmp}/outage"

  watch
  soon grep -q 'cannot record the end' "${log}"
  set_clock $((start_epoch + five_minutes))

  soon watcher_done
  grep -q 'gave up recording the end' "${log}"
}

@test "an oe end that never returns is stopped at the end of the retry window, and the watcher removes its run record" {
  # The watcher gives oe end a second between the termination signal and the kill.
  export SHORT_SLEEPS="0.1 0.2 1"
  touch "${tmp}/hang"

  watch
  soon test -s "${tmp}/oe-calls"
  set_clock $((start_epoch + 300))

  soon watcher_done
  grep -q 'did not return within the retry window' "${log}"
  grep -q 'gave up recording the end' "${log}"
}

# Succeeds once process $1 runs sleep, so the directory it was started in is its working directory.
runs_sleep() {
  [ "$(ps -o comm= -p "$1" 2>/dev/null | sed 's|.*/||')" = sleep ]
}

# Starts a sleep that no agent started, working in directory $1, and adds its process ID to the bystanders.
bystander() {
  (cd "$1" && exec sleep 1000) </dev/null >/dev/null 2>&1 3>&- &
  echo $! >>"${tmp}/bystanders"
  soon runs_sleep $!
}

# As bystander, with a terminal of its own from a parent that waits outside the worktree.
bystander_with_terminal() {
  (cd / && exec python3 -I -c 'import os, pty, sys
pid, fd = pty.fork()
if pid == 0:
    os.chdir(sys.argv[1])
    os.execvp("sleep", ["sleep", "1000"])
open(sys.argv[2], "w").write(str(pid))
os.waitpid(pid, 0)' "$1" "${tmp}/tty-pid") </dev/null >/dev/null 2>&1 3>&- &
  soon test -s "${tmp}/tty-pid"
  printf '%s\n' "$(<"${tmp}/tty-pid")" >>"${tmp}/bystanders"
  soon runs_sleep "$(<"${tmp}/tty-pid")"
}

@test "the sweep stops what the agent left in a session of its own in the worktree, and leaves alone a terminal there, a sibling worktree, and the rest of the host" {
  export FAKE_AGENT_MODE=detached OE_KILL_GRACE=1
  # The real lsof finds the processes.
  test_path="${BATS_TEST_DIRNAME}/testdata/watch-bin:${BATS_FILE_TMPDIR}/harnesses:${system_path}"
  mkdir "${wt}0"
  bystander_with_terminal "${wt}"
  bystander "${wt}0"
  bystander "${tmp}"

  watch

  soon watcher_done
  gone "$(<"${agent}/child")"
  told_end exit:0
  [ "$(wc -l <"${tmp}/bystanders")" -eq 3 ]
  while read -r pid; do
    kill -0 "${pid}" || {
      echo "stopped a bystander: ${pid}, of $(tr '\n' ' ' <"${tmp}/tty-pid") with the terminal"
      return 1
    }
  done <"${tmp}/bystanders"
}
