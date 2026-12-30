#!/usr/bin/env bash
# A stand-in for gh that answers locate.sh about Issue 9 of o/r from issue.json and linked in FAKE_GH. Any other call fails.
case "$*" in
'issue view 9 -R o/r --json state,stateReason,url') cat "${FAKE_GH}/issue.json" ;;
'issue develop --list 9 -R o/r') cat "${FAKE_GH}/linked" ;;
*)
  echo "unexpected gh call: $*" >&2
  exit 1
  ;;
esac
