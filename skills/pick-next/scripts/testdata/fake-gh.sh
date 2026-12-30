#!/usr/bin/env bash
# A stand-in for gh that answers the queries of pick.sh for o/r from issues.json, prs.json, and discussions.json in FAKE_GH, each a
# list of nodes that it returns as one page. A read whose file is missing fails, and so does any other call, such as a write.
[[ "$1 $2" == "api graphql" ]] || {
  echo "unexpected gh call: $*" >&2
  exit 1
}
[[ "$*" == *"owner=o"*"repo=r"* ]] || {
  echo "unexpected repository: $*" >&2
  exit 1
}
case "$*" in
*"discussions("*) connection=discussions file=discussions ;;
*"pullRequests("*) connection=pullRequests file=prs ;;
*"issues("*) connection=issues file=issues ;;
*)
  echo "unexpected query: $*" >&2
  exit 1
  ;;
esac
[[ -e "${FAKE_GH}/${file}.json" ]] || {
  echo "cannot read ${connection}" >&2
  exit 1
}
jq -c --arg c "${connection}" '{data: ({repository: {($c): {pageInfo: {hasNextPage: false, endCursor: null}, nodes: .}}}
  + if $c == "issues" then {viewer: {login: "me"}} else {} end)}' "${FAKE_GH}/${file}.json"
