#!/usr/bin/env bash
# A stand-in for gh that answers oe's reads and writes from a test's GitHub state.
#
# - OE_GITHUB names the state file that the test writes.
# - fake-github.jq turns the state into the response GitHub would send to a read.
# - fake-github-write.jq applies a write to the state, and this script saves the new state.
# - The --jq filter is then applied to that response, as gh applies it.
# - A call whose arguments contain GH_FAIL fails as if GitHub were down, and changes nothing.
# - While the file GH_FAIL_WHILE names holds a line, a call whose arguments contain the file's first line fails as for GH_FAIL,
#   so a test ends an outage at a point it controls, even for a process that read its environment earlier.
# - A call whose arguments contain GH_HANG returns nothing for 30 seconds, far past any read limit a test sets, as if GitHub never answered.
# - A call whose arguments contain GH_ANSWER_TO succeeds with the text GH_ANSWER, as if GitHub had sent that,
#   and adds a line to $OE_GITHUB.answered, so a test sees how often it was asked.
# - OE_GITHUB_NEXT, when set, names a state file that replaces the state at the second Epic read.
#   It models GitHub changing between two oe ready runs, at a point the test controls.
# - OE_GITHUB_AT_ISSUE_READ, when set, names a state file that replaces the state at the next read of one Issue, and is removed by that.
#   It models GitHub changing between the reads of one oe ready run.
# - GH_FAIL_EPIC_READ=N fails only the Nth Epic read, as if GitHub were down for one oe ready run.
#   It also appends each Epic read's epoch second to $OE_GITHUB.epic-read-times, one line per read.
# - GH_RATE_LIMIT_UNTIL=EPOCH makes every GraphQL call fail as GitHub does with an exhausted bucket until that real epoch second.
#   api rate_limit then reports the GraphQL bucket empty until that second, and full after it.
# - GH_REST_RATE_LIMIT_UNTIL=EPOCH does the same for every REST call and the REST bucket, which api rate_limit names core.
# - Each Epic read appends a line to $OE_GITHUB.polls, and each read of one Issue appends its number to $OE_GITHUB.issue-reads,
#   so a test counts the polls and the reads that they make.
# - OE_CLOCK names a file of epoch seconds, which a test's date shim prints, and each Epic read adds OE_CLOCK_STEP seconds to it,
#   so time passes between two polls at a point the test controls.
#
# | gh call | Answered as |
# |---|---|
# | api rate_limit | the buckets, as GH_RATE_LIMIT_UNTIL and GH_REST_RATE_LIMIT_UNTIL say |
# | api graphql with the Epic query | epic |
# | api graphql with the IssueBranches query | issue_branches QUERY |
# | api graphql with the checks page query, oid=SHA, and after=CURSOR | checks SHA:CURSOR |
# | api graphql with the commits page query, number=N, and before=CURSOR | commits N:CURSOR |
# | api graphql with the OwnerPull query, number=N | owner_pull N |
# | api graphql with the pull request query, number=N | head N |
# | api graphql with num=N | issue N |
# | api repos/o/r/pulls | pulls |
# | api repos/o/r/pulls/N | pull_rest N |
# | api repos/o/r/commits/SHA | commit SHA |
# | api repos/o/r/commits/SHA/statuses | statuses SHA |
# | api repos/o/r/activity with ref=refs/heads/BRANCH | activity BRANCH |
# | api repos/o/r/compare/BASE...HEAD | compare BASE...HEAD |
# | api repos/o/r | repo |
# | api repos/o/r/git/ref/heads/BRANCH | ref BRANCH |
# | api repos/o/r/issues/N/comments | comments N |
# | api repos/o/r/issues/N | issue_rest N |
# | api user | user |
# | api installation/repositories | installation |
# | api -X POST repos/o/r/git/refs | the write create_ref |
# | api -X POST repos/o/r/issues/N/assignees | the write assign N |
# | api -X POST repos/o/r/issues/N/comments | the write comment N, where N is an Issue or a pull request |
# | api -X POST repos/o/r/statuses/SHA | the write status SHA |
# | api -X PATCH repos/o/r/issues/N | the write edit_issue N |
# | api -X PATCH repos/o/r/pulls/N | the write edit_pull N |
# | api -X PUT repos/o/r/pulls/N/update-branch | the write update_branch N |
# | api graphql with the convertPullRequestToDraft mutation, id=PR_N | the write convert_to_draft PR_N |
# | api graphql with the markPullRequestReadyForReview mutation, id=PR_N | the write mark_ready PR_N |
# | api graphql with the node(id query, id=PR_N | conversion_event PR_N |
# | pr checks N | pr_checks N |
# | run view --job N | A log that names the job, which gh refuses while any check still runs |
set -uo pipefail

args="$*"
if [[ -n "${GH_FAIL:-}" && "${args}" == *"${GH_FAIL}"* ]]; then
  echo "gh: HTTP 502" >&2
  exit 1
fi
if [[ -n "${GH_FAIL_WHILE:-}" && -s "${GH_FAIL_WHILE}" && "${args}" == *"$(head -n1 "${GH_FAIL_WHILE}")"* ]]; then
  echo "gh: HTTP 502" >&2
  exit 1
fi
if [[ -n "${GH_ANSWER_TO:-}" && "${args}" == *"${GH_ANSWER_TO}"* ]]; then
  echo >>"${OE_GITHUB}.answered"
  printf '%s\n' "${GH_ANSWER}"
  exit 0
fi
if [[ -n "${GH_HANG:-}" && "${args}" == *"${GH_HANG}"* ]]; then
  exec /bin/sleep 30
fi

filter="." path="" query="" num="" method=GET fields=()
while [[ $# -gt 0 ]]; do
  case "$1" in
  api) ;;
  --jq) filter="$2" && shift ;;
  -X | --method) method="$2" && shift ;;
  -f | -F)
    case "$2" in
    query=*) query="${2#query=}" ;;
    num=*) num="${2#num=}" ;;
    *) ;;
    esac
    fields+=("$2")
    shift
    ;;
  *) [[ -n "${path}" ]] || path="$1" ;;
  esac
  shift
done

# Prints the value of the field $1.
field() {
  local pair
  for pair in ${fields[@]+"${fields[@]}"}; do
    [[ "${pair%%=*}" != "$1" ]] || printf '%s' "${pair#*=}"
  done
}

rate_limited=""
if [[ -n "${GH_RATE_LIMIT_UNTIL:-}" && $(date +%s) -lt "${GH_RATE_LIMIT_UNTIL}" ]]; then
  rate_limited=1
fi
rest_rate_limited=""
if [[ -n "${GH_REST_RATE_LIMIT_UNTIL:-}" && $(date +%s) -lt "${GH_REST_RATE_LIMIT_UNTIL}" ]]; then
  rest_rate_limited=1
fi
if [[ "${path}" == rate_limit ]]; then
  remaining=5000 core_remaining=5000
  [[ -z "${rate_limited}" ]] || remaining=0
  [[ -z "${rest_rate_limited}" ]] || core_remaining=0
  jq -n --argjson remaining "${remaining}" --argjson reset "${GH_RATE_LIMIT_UNTIL:-0}" \
    --argjson core_remaining "${core_remaining}" --argjson core_reset "${GH_REST_RATE_LIMIT_UNTIL:-null}" \
    '{resources: {core: {remaining: $core_remaining, reset: ($core_reset // ($reset + 3600))}, graphql: {remaining: $remaining, reset: $reset}}}' |
    jq -r "${filter}"
  exit
fi
if [[ "${path}" == graphql && -n "${rate_limited}" ]]; then
  echo "gh: GraphQL: API rate limit already exceeded for user ID 1. (HTTP 403)" >&2
  exit 1
fi
if [[ "${path}" != graphql && -n "${rest_rate_limited}" ]]; then
  echo "gh: API rate limit exceeded for user ID 1. (HTTP 403)" >&2
  exit 1
fi

here="${BASH_SOURCE[0]%/*}"
if [[ "${args}" == "run view --job "* ]]; then
  running="$(jq 'any(.issues[].pull_requests[]?.checks[]?; . == "in_progress")' "${OE_GITHUB}")" || exit 99
  if [[ "${running}" == true ]]; then
    echo "run 1 is still in progress; logs will be available when it is complete" >&2
    exit 1
  fi
  args="${args#run view --job }"
  echo "the log of job ${args%% *}"
  exit
fi
unexpected() {
  echo "fake gh: unexpected call: ${args}" >&2
  exit 99
}

if [[ "${path}" == graphql && ("${query}" == *convertPullRequestToDraft* || "${query}" == *markPullRequestReadyForReview*) ]]; then
  method=POST
fi
if [[ "${method}" == POST || "${method}" == PATCH || "${method}" == PUT ]]; then
  if [[ -n "${GH_EXPECT_WRITE_TOKEN:-}" && "${GH_TOKEN:-}" != "${GH_EXPECT_WRITE_TOKEN}" ]]; then
    echo "fake gh: unexpected credential for ${method} ${path}" >&2
    exit 1
  fi
  case "${method} ${path}" in
  PATCH\ */issues/*) call=edit_issue arg="${path#*/issues/}" ;;
  PATCH\ */pulls/*) call=edit_pull arg="${path#*/pulls/}" ;;
  PATCH\ *) unexpected ;;
  PUT\ */pulls/*/update-branch)
    n="${path#*/pulls/}"
    call=update_branch arg="${n%%/*}"
    ;;
  PUT\ *) unexpected ;;
  */git/refs) call=create_ref arg="" ;;
  */issues/*/assignees)
    n="${path#*/issues/}"
    call=assign arg="${n%%/*}"
    ;;
  */issues/*/comments)
    n="${path#*/issues/}"
    call=comment arg="${n%%/*}"
    ;;
  */statuses/*) call=status arg="${path##*/statuses/}" ;;
  *\ graphql)
    call=convert_to_draft arg="$(field id)"
    [[ "${query}" != *markPullRequestReadyForReview* ]] || call=mark_ready
    ;;
  *) unexpected ;;
  esac
  # The first line is the error of a refused write as JSON, or null, the second the new state, and the rest the filtered response.
  result="$(jq -nr --argjson state "$(<"${OE_GITHUB}")" --arg call "${call}" --arg arg "${arg}" \
    '([$ARGS.positional[] | index("=") as $i | {(.[:$i]): .[$i + 1:]}] | add // {}) as $fields |'$'\n'"$(<"${here}/fake-github-write.jq")"'
    | (.error | tojson), (.state | tojson), if .error then empty else .response | ('"${filter}"$'\n) end' \
    --args ${fields[@]+"${fields[@]}"})" || exit 99
  # The body of a pull request can be long, and cutting a long string with a pattern is slow in bash.
  {
    IFS= read -r error
    IFS= read -r state
    if [[ "${error}" != null ]]; then
      error="${error#\"}"
      echo "gh: ${error%\"}" >&2
      exit 1
    fi
    printf '%s\n' "${state}" >"${OE_GITHUB}"
    while IFS= read -r line; do printf '%s\n' "${line}"; done
  } <<<"${result}"
  exit
fi
[[ "${method}" == GET ]] || unexpected

case "${path}" in
pr)
  # Without --json, the real gh prints a table.
  [[ "${args}" == "pr checks "*" --json name,bucket,description,link"* ]] || unexpected
  arg="${args#pr checks }"
  call=pr_checks arg="${arg%% *}"
  ;;
graphql)
  if [[ "${query}" == *"node(id"* ]]; then
    call=conversion_event arg="$(field id)"
  elif [[ "${query}" == *subIssues* ]]; then
    call=epic arg=""
    echo epic >>"${OE_GITHUB}.polls"
    [[ -z "${OE_CLOCK:-}" ]] || echo $(($(cat "${OE_CLOCK}") + ${OE_CLOCK_STEP:-0})) >"${OE_CLOCK}"
    if [[ -n "${GH_FAIL_EPIC_READ:-}" ]]; then
      epic_reads=$(($(cat "${OE_GITHUB}.epic-reads" 2>/dev/null || echo 0) + 1))
      echo "${epic_reads}" >"${OE_GITHUB}.epic-reads"
      date +%s >>"${OE_GITHUB}.epic-read-times"
      if [[ "${epic_reads}" -eq "${GH_FAIL_EPIC_READ}" ]]; then
        echo "gh: HTTP 502" >&2
        exit 1
      fi
    fi
    if [[ -n "${OE_GITHUB_NEXT:-}" ]]; then
      reads=$(($(cat "${OE_GITHUB}.reads" 2>/dev/null || echo 0) + 1))
      echo "${reads}" >"${OE_GITHUB}.reads"
      [[ "${reads}" -ne 2 ]] || cp "${OE_GITHUB_NEXT}" "${OE_GITHUB}"
    fi
  elif [[ "${query}" == *'query IssueBranches('* ]]; then
    call=issue_branches arg="${query}"
  elif [[ "${query}" == *"object(oid"* ]]; then
    call=checks arg="$(field oid):$(field after)"
  elif [[ "${query}" == *\$before* ]]; then
    call=commits arg="$(field number):$(field before)"
  elif [[ "${query}" == *'query OwnerPull('* ]]; then
    call=owner_pull arg="$(field number)"
  elif [[ "${query}" == *"pullRequest(number"* ]]; then
    call=head arg="$(field number)"
  else
    call=issue arg="${num}"
    [[ ! -f "${OE_GITHUB_AT_ISSUE_READ:-}" ]] || mv "${OE_GITHUB_AT_ISSUE_READ}" "${OE_GITHUB}"
    echo "${num}" >>"${OE_GITHUB}.issue-reads"
  fi
  ;;
*/pulls\?*) call=pulls arg="" ;;
*/pulls/*) call=pull_rest arg="${path#*/pulls/}" ;;
*/statuses*)
  sha="${path#*/commits/}"
  call=statuses arg="${sha%%/*}"
  ;;
*/commits/*) call=commit arg="${path#*/commits/}" ;;
*/activity\?*)
  ref="${path#*ref=refs/heads/}"
  call=activity arg="${ref%%&*}"
  ;;
*/git/ref/heads/*) call=ref arg="${path#*/git/ref/heads/}" ;;
*/issues/*/comments*)
  n="${path#*/issues/}"
  call=comments arg="${n%%/*}"
  ;;
*/issues/*) call=issue_rest arg="${path#*/issues/}" ;;
*/compare/*)
  ref="${path#*/compare/}"
  call=compare arg="${ref%%\?*}"
  ;;
repos/o/r) call=repo arg="" ;;
user) call=user arg="" ;;
installation/repositories*) call=installation arg="" ;;
*) unexpected ;;
esac

# GitHub returns only the fields a query selects.
# The Issue read selects the total and the next page of the checks of its commits only through a fragment spread, so a query without one gets neither.
commit_pages=true
if [[ "${call}" == issue ]]; then
  selection="${query#*commits(}"
  [[ "${selection%%headRef*}" == *"...HeadChecks"* ]] || commit_pages=false
fi
head_state=false
[[ "${call}" != issue || "${query}" != *"statusCheckRollup { state }"* ]] || head_state=true

if [[ "${call}" == issue_branches ]]; then
  echo "${call}" >>"${OE_GITHUB}.calls"
else
  echo "${call} ${arg}" >>"${OE_GITHUB}.calls"
fi

jq -nr --argjson state "$(<"${OE_GITHUB}")" --arg call "${call}" --arg arg "${arg}" --argjson commit_pages "${commit_pages}" \
  --argjson head_state "${head_state}" \
  "$(<"${here}/fake-github.jq")"$'\n'"| (${filter})"
