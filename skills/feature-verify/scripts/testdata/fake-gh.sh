#!/usr/bin/env bash
# A stand-in for gh that prints the Verification Issue 9 of o/r and its open Issues from issue.json and open.json in FAKE_GH.
# Any other call fails, so a write or a read of another repository fails the test.
case "$*" in
"api graphql "*"owner=o"*"repo=r"*"number=9"*) cat "${FAKE_GH}/issue.json" ;;
"api --paginate repos/o/r/issues?state=open"*) cat "${FAKE_GH}/open.json" ;;
*)
  echo "unexpected gh call: $*" >&2
  exit 1
  ;;
esac
