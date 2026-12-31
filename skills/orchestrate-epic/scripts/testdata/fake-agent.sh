#!/usr/bin/env bash
# A stand-in for a harness's non-interactive command, such as claude -p, that oe start runs as the agent.
#
# - FAKE_AGENT_DIR names a directory where it records what it was given:
#   name (the command it ran as), args (every argument but the last, one per line), prompt (the last argument),
#   cwd, env (the environment), and pid, which is also its process group's ID once it runs under the watcher.
# - FAKE_AGENT_MODE picks what it does after recording:
#
# | Mode | Does |
# |---|---|
# | exit:N | Exits N at once |
# | release | Waits until the file release appears in FAKE_AGENT_DIR, then exits 0 |
# | hang | Never exits on its own, and exits on a termination signal |
# | stubborn | Never exits on its own, and ignores a termination signal once it has made the file stubborn |
# | child | Starts a child that never exits on its own, writes its PID to child, then hangs |
# | detached | Starts a child in a process session of its own with its cwd in the worktree, writes its PID to child, then exits 0 |
#
# Every mode that waits ends once FAKE_AGENT_DIR is gone, so a test run that was cut short leaves no fake agent behind.
set -uo pipefail

# The version log asks every harness for its version, which starts no agent. FAKE_VERSION_STATUS makes the answer fail.
if [[ "$*" == --version ]]; then
  [[ -z "${FAKE_VERSION_STATUS:-}" ]] || exit "${FAKE_VERSION_STATUS}"
  echo "9.8.7 (fake)"
  exit 0
fi

d="${FAKE_AGENT_DIR:?}"
[[ -d "${d}" ]] || mkdir -p "${d}"
echo "${0##*/}" >"${d}/name"
if (($# > 0)); then
  printf '%s' "${@: -1}" >"${d}/prompt"
  printf '%s\n' "${@:1:$#-1}" >"${d}/args"
fi
pwd -P >"${d}/cwd"
env >"${d}/env"

# Written last, so a test that finds it finds everything above.
echo $$ >"${d}/pid"

case "${FAKE_AGENT_MODE:-exit:0}" in
exit:*) exit "${FAKE_AGENT_MODE#exit:}" ;;
release)
  until [[ -e "${d}/release" ]]; do
    [[ -d "${d}" ]] || exit 0
    sleep 0.1
  done
  exit 0
  ;;
hang) while [[ -d "${d}" ]]; do sleep 1; done ;;
stubborn)
  trap '' TERM
  touch "${d}/stubborn"
  while [[ -d "${d}" ]]; do sleep 1; done
  ;;
child)
  sleep 1000 &
  echo $! >"${d}/child"
  while [[ -d "${d}" ]]; do sleep 1; done
  ;;
detached)
  # The child writes its own PID once it runs in its new session, and the agent exits only then.
  perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV' bash -c 'echo $$ >"$1/child"; while [[ -d "$1" ]]; do sleep 1; done' _ "${d}" </dev/null >/dev/null 2>&1 &
  until [[ -s "${d}/child" ]]; do sleep 0.1; done
  exit 0
  ;;
esac
