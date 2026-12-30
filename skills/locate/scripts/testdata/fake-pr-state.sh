#!/usr/bin/env bash
# A stand-in for pr-state.sh that prints the state of pull request 7 of o/r from pr.json in FAKE_GH, and fails while there is none.
[[ "$1 $2" == "o/r 7" ]] || {
  echo "unexpected pr-state call: $*" >&2
  exit 2
}
cat "${FAKE_GH}/pr.json"
