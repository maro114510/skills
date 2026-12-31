#!/usr/bin/env bats
# Tests for oe-watch.sh alone: how it runs, stops, and reports one agent process.
#
# - The watcher and the agent are real processes in groups of their own. testdata/fake-agent.sh stands in for claude.
# - oe-watch.sh runs from a directory where oe is a stand-in that records what it was called with, so a test sees
#   what the watcher tells oe end. test-oe-watch.bats runs the same path from oe start to the record on GitHub.
# - The clock is the file ${tmp}/clock, and the watcher's polls sleep a hundredth of a second, so no test waits for time to pass.
# - The stand-ins are tracked files in testdata/watch-bin, because macOS checks an executable for malware the first time
#   it runs, which takes half a second or more for each one a test writes.
# - lsof finds nothing here, so only the process group can stop the agent. test-oe-watch.bats tests the sweep of the
#   worktree with the real one.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# shellcheck disable=SC2016 # The stand-in for oe holds the expansions, not this suite.

load testdata/watch-helpers

start_id=0123456789abcdef0123456789abcdef
at=2027-01-15T08:00:00Z
start_epoch=1800000000

setup() {
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  record="${tmp}/shared-oe/.oe-runs/issue-5"
  wt="${tmp}/shared-oe/issue-5"
  log="${tmp}/run.log"
  agent="${tmp}/agent"
  export FAKE_AGENT_DIR="${agent}" FAKE_CLOCK="${tmp}/clock" FAKE_AGENT_MODE=exit:0
  mkdir -p "${tmp}/scripts" "${record}" "${wt}"
  unset OE_AGENT_LIMIT OE_KILL_GRACE OE_END_RETRY_WINDOW OE_END_RETRY_INTERVAL
  ln -s "${BATS_TEST_DIRNAME}/oe-watch.sh" "${BATS_TEST_DIRNAME}/oe-config.sh" "${tmp}/scripts/"
  # Fails as oe end does while GitHub is down, for as long as the file outage exists.
  printf '#!/bin/bash\necho "$*" >>"%s/oe-calls"\n[[ ! -e "%s/outage" ]]\n' "${tmp}" "${tmp}" >"${tmp}/scripts/oe"
  printf 'the prompt' >"${record}/prompt"
  set_clock "${start_epoch}"
}

teardown() {
  stop_watchers
}

# Replaces the clock in one step, so the watcher never reads it half written.
set_clock() {
  echo "$1" >"${tmp}/clock.next"
  mv "${tmp}/clock.next" "${tmp}/clock"
}

# Starts the watcher as oe start does, in a process session of its own, with only system directories on PATH besides
# the stand-ins, so no real harness can be reached.
watch() {
  PATH="${BATS_TEST_DIRNAME}/testdata/watch-bin:/usr/bin:/bin:/usr/sbin:/sbin" OE_WATCH_INTERVAL=0.05 \
    perl -MPOSIX -e 'POSIX::setsid() >= 0 or die "setsid: $!\n"; exec @ARGV or die "exec: $!\n"' \
    bash "${tmp}/scripts/oe-watch.sh" o/r 5 "${at}" "${start_id}" "${wt}" claude "${record}" "${start_epoch}" owner \
    </dev/null >>"${log}" 2>&1 3>&- &
  echo $! >"${record}/watcher"
}

# Succeeds once the command given succeeds, and fails when it has not within 20 seconds.
soon() {
  local end=$((SECONDS + 20))
  until "$@"; do
    ((SECONDS < end)) || return 1
    sleep 0.02
  done
}

gone() {
  ! kill -0 "$1" 2>/dev/null
}

# Succeeds once the watcher has read the clock $1 times.
clock_read() {
  [ "$(wc -l <"${tmp}/clock.reads")" -ge "$1" ]
}

# Succeeds when every call of oe was the end of this start, by an agent that was launched and ended as $1.
told_end() {
  local time='20[0-9-]{8}T[0-9:]{8}Z'
  [ -s "${tmp}/oe-calls" ] &&
    [ -z "$(grep -vE "^end o/r 5 ${at} ${start_id} $1 ${time} claude ${time}\$" "${tmp}/oe-calls")" ]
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

@test "an agent runs until the wall clock reaches the time limit, then is stopped and its end recorded" {
  export FAKE_AGENT_MODE=hang
  two_hours=7200

  watch
  soon test -s "${agent}/pgid"
  set_clock $((start_epoch + two_hours - 1))
  # A read already under way can still see the old clock, so the second read from here is the first sure to see the new one.
  soon clock_read $(($(wc -l <"${tmp}/clock.reads") + 3))
  kill -0 "$(cat "${agent}/pid")"
  [ ! -e "${tmp}/oe-calls" ]
  set_clock $((start_epoch + two_hours))

  soon watcher_done
  gone "$(cat "${agent}/pid")"
  told_end limit
  grep -q 'stopping the agent at the time limit' "${log}"
}

@test "an agent that ignores the termination signal is killed after the grace" {
  export FAKE_AGENT_MODE=stubborn OE_KILL_GRACE=1

  watch
  soon test -e "${agent}/stubborn"
  set_clock $((start_epoch + 7200))

  soon watcher_done
  gone "$(cat "${agent}/pid")"
  told_end limit
}

@test "a watcher asked to stop stops its agent first, then records the end" {
  export FAKE_AGENT_MODE=hang

  watch
  soon test -s "${agent}/pgid"
  kill -TERM "$(cat "${record}/watcher")"

  soon watcher_done
  gone "$(cat "${agent}/pid")"
  told_end signal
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
