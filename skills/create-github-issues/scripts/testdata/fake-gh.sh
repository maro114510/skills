#!/bin/bash
# A stand-in for gh that keeps the Issues of o/r in issues.json in FAKE_GH, numbered from 101. Any other call fails, and so does a
# relation to an Issue that does not exist, as on GitHub.
# - FAIL_CREATE names the title whose create is refused.
# - ERROR_AFTER names the title whose create answers HTTP 502 although the Issue exists, without its relations, which gh adds after it.
# - KILL_AFTER names the title whose create kills the process SCRIPT_PID once the Issue exists.
# - FAIL_CALLS holds the calls that fail, such as `issue edit`, one a line.
set -euo pipefail
file="${FAKE_GH}/issues.json"
[[ -e "${file}" ]] || echo '[]' >"${file}"
call="$1 $2"
shift 2
if grep -qxF "${call}" <<<"${FAIL_CALLS:-}"; then
  echo "HTTP 500: ${call}" >&2
  exit 1
fi
number="" title="" body="" parent=null blocked="" name="" query="" search=""
case "${call}" in "issue edit") number="$1" && shift ;; esac
while [[ $# -gt 0 ]]; do
  case "$1" in
  --repo) [[ "$2" == o/r ]] ;;
  --title) title="$2" ;;
  --body-file) [[ "$2" == - ]] && body="$(cat && echo x)" && body="${body%x}" ;;
  --parent) parent="$2" ;;
  --blocked-by) blocked="$2" ;;
  --search) search="$2" ;;
  --state | --json) ;;
  -f | -F)
    case "$2" in
    number=*) number="${2#*=}" ;;
    owner=o | name=r) name+="${2#*=}" ;;
    query=*) query="${2#*=}" ;;
    *) exit 1 ;;
    esac
    ;;
  *) echo "unexpected gh argument: $1" >&2 && exit 1 ;;
  esac
  shift 2
done
save() {
  jq "$@" "${file}" >"${file}.new"
  mv "${file}.new" "${file}"
}
case "${call}" in
"issue create")
  [[ "${title}" != "${FAIL_CREATE:-}" ]] || { echo "HTTP 422: Validation Failed" >&2 && exit 1; }
  [[ "${title}" != "${ERROR_AFTER:-}" ]] || parent=null blocked=""
  # shellcheck disable=SC2016 # The variables belong to jq.
  save --arg title "${title}" --arg body "${body}" --argjson parent "${parent}" --argjson blocked "[${blocked}]" '
    ([$parent // empty] + $blocked - map(.number)) as $unknown
    | if $unknown != [] then error("no Issue \($unknown)") else . end
    | . + [{number: (101 + length), title: $title, body: $body, parent: $parent, blocked_by: $blocked}]'
  [[ "${title}" != "${KILL_AFTER:-}" ]] || kill -KILL "${SCRIPT_PID}"
  [[ "${title}" != "${ERROR_AFTER:-}" ]] || { echo "HTTP 502: Bad Gateway" >&2 && exit 1; }
  jq -r '"https://github.com/o/r/issues/\(last.number)"' "${file}"
  ;;
"issue edit")
  # shellcheck disable=SC2016 # The variables belong to jq.
  save --argjson number "${number}" --arg body "${body}" '(.[] | select(.number == $number)).body = $body'
  ;;
"issue list")
  # GitHub matches words of the title, so an Issue whose title only contains the searched one is found too.
  jq --arg title "${search#in:title }" 'map(select(.title | contains($title)) | {title, url: "https://github.com/o/r/issues/\(.number)"})' "${file}"
  ;;
"api graphql")
  [[ "${name}" == or && "${query}" == *"parent { number }"*"blockedBy("*"subIssues("* ]] || exit 1
  jq --argjson number "${number}" '. as $all | .[] | select(.number == $number) | {data: {repository: {issue: {
    id: "I_\(.number)",
    parent: (if .parent then {number: .parent} else null end),
    blockedBy: {nodes: [.blocked_by[] | {number: .}]},
    subIssues: {nodes: [$all[] | select(.parent == $number) | {id: "I_\(.number)", number}]}}}}}' "${file}"
  ;;
*) echo "unexpected gh call: ${call}" >&2 && exit 1 ;;
esac
