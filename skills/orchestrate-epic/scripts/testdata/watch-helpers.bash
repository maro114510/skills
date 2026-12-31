# shellcheck shell=bash
# shellcheck disable=SC2154 # tmp is set by the setup of the suite that loads this file.
# Helpers for tests that run oe start, whose watcher outlives the call: a fake harness, waiting, and cleanup.
# A suite loads this file, calls fake_harness in setup with $tmp set, and calls stop_watchers in teardown.

# Links testdata/fake-agent.sh into ${tmp}/bin as claude, opencode, and dsh, and clears every harness variable,
# so a test sets only the harness it needs and the caller's harness never decides which agent runs.
# A test that puts a file of its own at one of these paths removes the link first, because a write goes through it into the repository.
fake_harness() {
  local name
  for name in claude opencode dsh; do
    ln -s "${BATS_TEST_DIRNAME}/testdata/fake-agent.sh" "${tmp}/bin/${name}"
  done
  unset CLAUDECODE CLAUDE_CODE_SESSION_ID OPENCODE OPENCODE_SESSION_ID DSH_SESSION_ID
  unset OE_AGENT_LIMIT OE_WATCH_INTERVAL OE_KILL_GRACE OE_END_RETRY_WINDOW OE_END_RETRY_INTERVAL OE_START_WAIT
  export FAKE_AGENT_DIR="${tmp}/agent"
  export FAKE_AGENT_MODE=exit:0
}

# Succeeds once the command given succeeds, trying again after a short pause for up to $1 seconds of real time.
eventually() {
  local end=$((SECONDS + $1))
  shift
  until "$@"; do
    ((SECONDS <= end)) || return 1
    /bin/sleep 0.01
  done
}

# Succeeds when no watcher runs for Issue $1, 5 by default: its run record is gone.
watcher_done() {
  [ ! -e "${tmp}/shared-oe/.oe-runs/issue-${1:-5}" ]
}

# Succeeds when no run record names a watcher that still runs. A record left by a watcher killed with SIGKILL names
# a dead process, and a zombie counts as finished, which kill -0 would not say.
no_watcher_runs() {
  local f pid
  for f in "${tmp}"/shared-oe/.oe-runs/*/watcher; do
    [ -f "${f}" ] && pid="$(cat "${f}")" && [ -n "${pid}" ] || continue
    case "$(ps -o stat= -p "${pid}" 2>/dev/null)" in "" | Z*) ;; *) return 1 ;; esac
  done
  return 0
}

# Releases a fake agent that waits, gives every watcher a few seconds to finish, then kills whatever
# a run record or the fake agent still names, so a test leaves nothing running.
stop_watchers() {
  local f pid
  # The agent may not have made its directory yet, and it waits for a release made before it started too.
  [ -d "${FAKE_AGENT_DIR}" ] || mkdir -p "${FAKE_AGENT_DIR}"
  : >"${FAKE_AGENT_DIR}/release"
  eventually 5 no_watcher_runs || true
  # A watcher leads a process group of its own, which holds its timer too. A watcher killed before it made the
  # group, such as one held at launch by a test, answers only to its own process ID.
  for f in "${tmp}"/shared-oe/.oe-runs/*/watcher; do
    [ -f "${f}" ] && pid="$(cat "${f}")" && [ -n "${pid}" ] &&
      {
        kill -KILL "${pid}" 2>/dev/null
        kill -KILL -- "-${pid}" 2>/dev/null
      }
  done
  [ -f "${FAKE_AGENT_DIR}/child" ] && kill -KILL "$(cat "${FAKE_AGENT_DIR}/child")" 2>/dev/null
  for f in "${tmp}"/shared-oe/.oe-runs/*/agent "${FAKE_AGENT_DIR}/pid"; do
    [ -f "${f}" ] && pid="$(cat "${f}")" && [ -n "${pid}" ] && kill -KILL -- "-${pid}" 2>/dev/null
  done
  return 0
}
