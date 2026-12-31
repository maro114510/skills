#!/usr/bin/env bash
# Stands in for gh in tests/github-shapes-tell.bats: it answers the read of the open Issues with TELL_OPEN, and records what is created in TELL_CREATED.
# With TELL_FAIL it fails the read as gh does.
case "$1 $2" in
"api repos/o/r/issues?state=open&creator=github-actions%5Bbot%5D&per_page=100")
  [[ -z "${TELL_FAIL:-}" ]] || {
    echo "gh: HTTP 502" >&2
    exit 1
  }
  echo "${TELL_OPEN:-[]}"
  ;;
"issue create")
  printf '%s\n' "$@" >>"${TELL_CREATED:?}"
  echo "https://github.com/o/r/issues/7"
  ;;
*)
  echo "unexpected call: $*" >&2
  exit 64
  ;;
esac
