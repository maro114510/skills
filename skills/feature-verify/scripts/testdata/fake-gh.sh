#!/bin/bash
# A stand-in for gh that keeps GitHub in FAKE_GH: the Verification Issue 9 of o/r in issue.json, its open Issues in open.json, the Issues
# the account opened in mine.json, newest first, and the comments on Issue 9 in comments.
# - A write named in FAKE_FAIL fails. A create that fails has still made its Issue and prints no URL, as gh does when GitHub errors after it.
# - Issue 9 is known by its URL only, because gh can read a bare number as an Issue of another remote's repository.
# - Any other call fails, so an unexpected write or a read of another repository fails the test.
# shellcheck disable=SC2016 # the variables are jq's.
set -euo pipefail

fails() {
  [[ " ${FAKE_FAIL:-} " != *" $1 "* ]] || {
    echo "GitHub failed at $1" >&2
    exit 1
  }
}

# change <file> <jq arguments>...: replaces the file with what the filter makes of it.
change() {
  local file="${FAKE_GH}/$1" changed
  shift
  changed="$(jq -c "$@" "${file}")"
  printf '%s\n' "${changed}" >"${file}"
}

case "$*" in
"api graphql "*"owner=o"*"repo=r"*"number=9"*) cat "${FAKE_GH}/issue.json" ;;
"api --paginate repos/o/r/issues?state=open"*) cat "${FAKE_GH}/open.json" ;;
"issue list --author @me --state open --limit 100 --json url,title,body")
  fails list
  cat "${FAKE_GH}/mine.json"
  ;;
"issue create --title "*" --body-file -")
  url="https://github.com/o/r/issues/$((20 + $(jq length "${FAKE_GH}/mine.json")))"
  change mine.json --arg url "${url}" --arg title "$4" --rawfile body /dev/stdin '[{$url, $title, $body}] + .'
  fails create
  echo "${url}"
  ;;
"issue edit https://github.com/o/r/issues/9 --add-blocked-by "*)
  fails link
  change issue.json --arg url "$5" --slurpfile mine "${FAKE_GH}/mine.json" '.data.repository.issue.blockedBy |= (.totalCount += 1
    | .nodes += [{url: $url, state: "OPEN", stateReason: null, body: ($mine[0] | map(select(.url == $url))[0].body // "")}])'
  echo "https://github.com/o/r/issues/9"
  ;;
"issue edit "*" --body-file -") change mine.json --arg url "$3" --rawfile body /dev/stdin 'map(if .url == $url then .body = $body else . end)' ;;
"issue comment https://github.com/o/r/issues/9 --body-file "*)
  fails comment
  cat "$5" >>"${FAKE_GH}/comments"
  echo "https://github.com/o/r/issues/9#issuecomment-1"
  ;;
"issue close https://github.com/o/r/issues/9 --reason completed") change issue.json '.data.repository.issue.state = "CLOSED"' ;;
*)
  echo "unexpected gh call: $*" >&2
  exit 1
  ;;
esac
