#!/usr/bin/env bash
# A stand-in for gh in the tests of lock.sh. It answers from files in FAKE_GH_DIR, through REST and through GraphQL alike.
#
# - pulls.<page>.json holds one REST page of the branch's closed pull requests in this repository, forks.json the merged pull requests
#   from forks whose head branch has the same name, which only GraphQL lists, and issue.json the Issue.
# - exhausted.rest or exhausted.graphql makes every call of that API fail on the rate limit, exhausted.rest.issue only the Issue's REST
#   read, and fail.pulls or fail.issue makes that REST read fail for another reason.
# - A GraphQL-backed call adds a line to violations unless the same read through REST failed on the rate limit first.
d="${FAKE_GH_DIR}"
repository="${GH_REPO:-acme/widgets}"
[[ "${repository}" == */*/* ]] || repository="${GH_HOST}/${repository}"
call="$*"
case "$1" in
browse)
  [ "${GH_BROWSER:-}" = echo ] || exit 2
  printf 'https://%s\n' "${repository}"
  exit 0
  ;;
api) cmd=api && shift ;;
*) cmd="$1 $2" && shift 2 ;;
esac
target="" filter="." paginate="" hostname="${GH_HOST}" selected_repo="" fields="" branch="" owner="" repo=""
while [ $# -gt 0 ]; do
  case "$1" in
  --jq) filter="$2" && shift ;;
  --hostname) hostname="$2" && shift ;;
  --repo) selected_repo="$2" && shift ;;
  --json) fields="$2" && shift ;;
  --paginate) paginate=1 ;;
  -f)
    case "$2" in
    branch=*) branch="${2#branch=}" ;;
    owner=*) owner="${2#owner=}" ;;
    repo=*) repo="${2#repo=}" ;;
    esac
    shift
    ;;
  -*) ;;
  *) target="$1" ;;
  esac
  shift
done
[ "${cmd}" != api ] || [ "${hostname}" = "${repository%%/*}" ] || exit 1
[ "${cmd}" = api ] && [ "${target}" = graphql ] && cmd="api graphql"
case "${cmd}" in
"api graphql" | "issue view")
  read=pulls
  [ "${cmd}" != "issue view" ] || read=issue
  [ -e "${d}/rest-limited.${read}" ] || echo "${call}" >>"${d}/violations"
  if [ -e "${d}/exhausted.graphql" ]; then
    echo "GraphQL: API rate limit already exceeded for user ID 1." >&2
    exit 1
  fi
  ;;
api)
  read="other"
  case "${target}" in
  "repos/acme/widgets/pulls?"*) read=pulls ;;
  "repos/acme/widgets/issues/"*) read=issue ;;
  esac
  if [ -e "${d}/exhausted.rest" ] || [ -e "${d}/exhausted.rest.${read}" ]; then
    : >"${d}/rest-limited.${read}"
    echo "gh: API rate limit exceeded for user ID 1. (HTTP 403)" >&2
    exit 1
  fi
  if [ -e "${d}/fail.${read}" ]; then
    echo "gh: Bad Gateway (HTTP 502)" >&2
    exit 1
  fi
  ;;
*) exit 2 ;;
esac
# Keeps only the fields a --json flag asked for, as gh does.
pick() { jq --arg f "${fields}" 'map(with_entries(select(.key as $k | $f | split(",") | index($k))))'; }
case "${cmd}" in
api)
  case "${target}" in
  # Without state=closed the endpoint lists only open pull requests, so a merged one never shows.
  "repos/acme/widgets/pulls?"*"head=acme:feat/issue-7"*"state=closed"* | "repos/acme/widgets/pulls?"*"state=closed"*"head=acme:feat/issue-7"*)
    for page in "${d}"/pulls.*.json; do
      jq -r "${filter}" "${page}" || exit 1
      [ -n "${paginate}" ] || break
    done
    ;;
  "repos/acme/widgets/pulls?"*) echo '[]' | jq -r "${filter}" ;;
  "repos/acme/widgets/issues/7") jq -r "${filter}" "${d}/issue.json" ;;
  *) exit 2 ;;
  esac
  ;;
"api graphql")
  [ "${branch}" = feat/issue-7 ] && [ "${owner}/${repo}" = acme/widgets ] || exit 2
  forks="${d}/forks.json"
  for page in "${d}"/pulls.*.json; do
    jq -rs "{
      data: {repository: {pullRequests: {nodes:
        (.[0] | map(select(.merged_at != null) | {headRefOid: .head.sha, isCrossRepository: false}))
        + (.[1] // [] | map({headRefOid: .head.sha, isCrossRepository: true}))
      }}}
    } | ${filter}" "${page}" "${forks}" || exit 1
    [ -n "${paginate}" ] || break
    forks=/dev/null
  done
  ;;
"issue view")
  [ "${target}" = 7 ] && [ "${selected_repo}" = "${repository}" ] || exit 2
  jq '[{state: (.state | ascii_upcase)}]' "${d}/issue.json" | pick | jq -r ".[0] | ${filter}"
  ;;
*) exit 2 ;;
esac
