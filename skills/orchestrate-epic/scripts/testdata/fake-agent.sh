#!/usr/bin/env bash
# A stand-in for a harness's non-interactive command, such as claude -p, that oe start runs as the agent.
#
# - FAKE_AGENT_DIR names a directory where it records what it was given:
#   name (the command it ran as), args (every argument but the last, one per line), prompt (the last argument),
#   cwd, env (the environment), pid, and pgid.
# - FAKE_AGENT_MODE picks what it does after recording:
#
# | Mode | Does |
# |---|---|
# | exit:N | Exits N at once |
# | release | Waits until the file release appears in FAKE_AGENT_DIR, then exits 0 |
# | hang | Never exits on its own, and exits on a termination signal |
# | stubborn | Never exits on its own, and ignores a termination signal |
# | child | Starts a child that never exits on its own, writes its PID to child, then hangs |
set -uo pipefail

d="${FAKE_AGENT_DIR:?}"
mkdir -p "${d}"
basename "$0" >"${d}/name"
if (($# > 0)); then
  printf '%s' "${@: -1}" >"${d}/prompt"
  printf '%s\n' "${@:1:$#-1}" >"${d}/args"
fi
pwd -P >"${d}/cwd"
env >"${d}/env"
echo $$ >"${d}/pid"
ps -o pgid= -p $$ | tr -d ' ' >"${d}/pgid"

case "${FAKE_AGENT_MODE:-exit:0}" in
exit:*) exit "${FAKE_AGENT_MODE#exit:}" ;;
release)
  until [[ -e "${d}/release" ]]; do sleep 0.1; done
  exit 0
  ;;
hang) while :; do sleep 1; done ;;
stubborn)
  trap '' TERM
  while :; do sleep 1; done
  ;;
child)
  sleep 1000 &
  echo $! >"${d}/child"
  while :; do sleep 1; done
  ;;
esac
