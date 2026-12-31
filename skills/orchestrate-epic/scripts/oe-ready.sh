#!/usr/bin/env bash
# oe ready
#
# Prints the next action of every child Issue of an Epic.
# It reads GitHub only, through gh, and writes nothing but its own local cache.
# The actions follow the next-action table in docs/design/orchestrate-epic.md.
#
# Usage
#
#   oe ready <owner/repo> <epic-number>
#
# - OE_NOW sets the current time in epoch seconds.
# - OE_READ_TIMEOUT sets the seconds one GitHub read may take, read_timeout by default.
#   A read that has not returned by then fails as any failed read does, so a run fails within that time of starting the read that hangs.
# - oe ready keeps what it read of each open Issue in a cache per repository and Epic, under $XDG_CACHE_HOME/orchestrate-epic/ready, ~/.cache by default,
#   which every oe ready run and every poll of oe wait share, so a wake that runs oe ready and then oe wait reads no unchanged Issue twice.
#   A later run reads an open Issue again only when what the lighter reads below show has changed, a time that decides its action has passed,
#   or the version of oe's scripts or skills.bot that made the cached line differ; a missing or unreadable entry is read again too.
#   It reads it on every run while the state of its head's checks is FAILURE or ERROR.
#   The cache only saves reads and can be deleted at any time. When it cannot be made or written, a run reads every open Issue.
# - OE_READY_CACHE names another directory to use as that cache. Entries are still checked against the repository and Epic.
#
# Output
#
# - Each line holds an Issue number, an action, a reason, the command that the action runs, and the Issue's title, separated by tabs.
#   The command is oe start for an action that starts an agent, oe hold for hold, and empty for every other action, except the one below.
#   The title comes from the Epic read, with each tab and line break written as a space.
# - A wait-answer line holds the open hold or question in its reason, with each line break written as \n,
#   and its command is the oe question --answer call that records the person's reply, ending in <reply>.
# - Lines are sorted by Issue number.
# - oe-ready.jq lists every action and the row it comes from.
#
# Exit codes
#
# | Code | Meaning | Output |
# |---|---|---|
# | 0 | Every Issue was classified | One line per Issue |
# | 1 | A GitHub read failed or did not return within OE_READ_TIMEOUT | Nothing |
# | 2 | The arguments, or git config skills.bot, are invalid | Nothing |
# | 3 | The read holds a state that every retry reads the same way, such as more than 100 child Issues or review threads, until a person changes it on GitHub, or a record by a Bot that git config skills.bot does not name, until a person sets it | Nothing |
#
# Files
#
# | File | Holds |
# |---|---|
# | oe-ready-epic.graphql | The Epic read |
# | oe-ready-issue.graphql | The read of one Issue |
# | oe-ready-checks.graphql | One more page of checks on a commit |
# | oe-ready-commits.graphql | One more page of the commits of a pull request |
# | oe-ready-head.graphql | The light read of one open pull request |
# | oe-ready.jq | Every rule that turns a response into an action |
# | oe-records.jq | Which comments count as holds, questions, answers, requests, and engineer input |
# | oe-marker.jq | The working marker and whether it is live, which oe question reads too |
# | oe-facts.jq | The wait state, a commit's verdict, the push time, and a marker's result, which oe question reads too |
# | oe-config.sh | The limits and names shared with oe's writers |
#
# Reads, in order
#
# 1. The Epic read gives the default branch name and the child Issues.
# 2. One batched read gives the head of each open Issue's branch and each open pull request from it in this repository, with that pull request's head.
#    It never lists the repository's open pull requests, so it does not grow with their number.
# 3. Commit statuses give the verdicts on each head, with the time of each.
# 4. Repository activity gives the push time of each head.
# 5. One read per open Issue gives everything else, the working marker in its body included.
#    A closed Issue is done on read 1 alone and gets no read of its own.
#    If the Issue has more than 100 comments, read all of them, since a hold, a question, an answer, or an end record past the last 100 decides it too.
#    If its Verifier marker's SHA is no open pull request head, commit statuses give that SHA's verdicts, as read 3 does for a head.
# 6. With the cache, one light read of each open pull request gives its update time, whether it conflicts,
#    whether it is a draft, its review threads, and the state of its head's checks.
#    Read 2's branch heads cover open Issues with no open pull request too.
#    Commit statuses give the verdict of the Verifier marker's SHA that the cached line read apart from the heads.
#    An open Issue is read again when its update time, its dependencies, its branch, the head of its pull request, that head's verdict or its time,
#    the verdict or its time on that marker's SHA, or the light read changed,
#    or at the time next_deadline in oe-ready.jq gives: a head moved during the read, a working marker's end plus 2 minutes or its expiry, or a head's 10 minutes with no checks.
#    It is also read again while the light read gives FAILURE or ERROR as the state of the head's checks:
#    a replaced cancelled run or a failed verify status keeps that state while another check finishes or starts again.
#    Until then its line is the one from the run that read it, so the seconds in its reason are from that run.
#    Read 5 asks for that state too, and its line is cached only when the two reads got the same one,
#    so a check that changed between them leaves no line cached under a state it was not decided on.
#
# Read 5 holds the last 20 commits of an open pull request and 100 checks of each commit, and one more read per page gives the rest.
# No read covers the default branch's checks, so its state never decides an action.
set -uo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-bot.sh"

usage() {
  echo "$1" >&2
  echo "Usage: oe ready <owner/repo> <epic-number>" >&2
  exit 2
}

# The prefix oe-ready.jq puts on the error of a state that every retry reads the same way.
permanent="[permanent] "

fail() {
  echo "oe ready: $1" >&2
  [[ "$1" != *"${permanent}"* ]] || exit 3
  exit 1
}

[[ $# -ge 2 ]] || usage "Expected <owner/repo> <epic-number>"
[[ "$1" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "Invalid repository: $1"
[[ "$2" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Epic number: $2"
repo="$1"
epic="$2"
shift 2
[[ $# -eq 0 ]] || usage "Unknown argument: $1"

now="$(oe_now)" || usage "OE_NOW must be epoch seconds"
[[ -z "${OE_READ_TIMEOUT:-}" || "${OE_READ_TIMEOUT}" =~ ^[1-9][0-9]*$ ]] || usage "OE_READ_TIMEOUT must be whole seconds above 0"

epic_query="$(<"${dir}/oe-ready-epic.graphql")" || fail "cannot read oe-ready-epic.graphql"
issue_query="$(<"${dir}/oe-ready-issue.graphql")" || fail "cannot read oe-ready-issue.graphql"
checks_query="$(<"${dir}/oe-ready-checks.graphql")" || fail "cannot read oe-ready-checks.graphql"
commits_query="$(<"${dir}/oe-ready-commits.graphql")" || fail "cannot read oe-ready-commits.graphql"
head_query="$(<"${dir}/oe-ready-head.graphql")" || fail "cannot read oe-ready-head.graphql"
trust="$(<"${dir}/oe-records.jq")" || fail "cannot read oe-records.jq"
marker="$(<"${dir}/oe-marker.jq")" || fail "cannot read oe-marker.jq"
facts_rules="$(<"${dir}/oe-facts.jq")" || fail "cannot read oe-facts.jq"
rules="$(<"${dir}/oe-ready.jq")" || fail "cannot read oe-ready.jq"
rules="${trust}"$'\n'"${marker}"$'\n'"${facts_rules}"$'\n'"${rules}"
bot="$(bot_def)" || usage "Invalid git config skills.bot"
# Whether rows 12 and 13 read a PR's draft state, which git config skills.oe.markReady set to false turns off.
mark_ready=false
if mark_ready_enabled; then mark_ready=true; fi

# The cache directory of this repository and Epic, OE_READY_CACHE when set, and empty when none can be made.
# It is made at the first write, so a run that reads no Issue leaves nothing behind.
cache_scope="$(LC_ALL=C tr '[:upper:]' '[:lower:]' <<<"${repo}")/${epic}"
cache="${OE_READY_CACHE:-}"
if [[ -z "${cache}" && -n "${XDG_CACHE_HOME:-${HOME:-}}" ]]; then
  cache="${XDG_CACHE_HOME:-${HOME}/.cache}/orchestrate-epic/ready/${cache_scope}"
fi
# A cached line holds only while the version of oe's scripts, the bot, and the draft state setting that made it are unchanged, so an upgraded skill never reuses an old line.
# The version is the content of every file oe ready reads, since the skill carries no version number of its own.
rules_key="$({ cat "${dir}"/oe-ready* "${dir}/oe-config.sh" "${dir}/oe-bot.sh" "${dir}/oe-records.jq" "${dir}/oe-marker.jq" "${dir}/oe-facts.jq" &&
  printf '%s\n%s\n' "${bot}" "${mark_ready}"; } | cksum | tr -d ' \t')" || fail "cannot read the version of oe's scripts"

# Prints the jq program that runs the entry point $1 of oe-ready.jq, with pr_heads set to $2 and marker_heads to $3.
program() {
  marker_jq_prelude "${now}"
  printf 'def no_checks_grace: %s; def repair_cap: %s; def mark_ready: %s;\n' "${no_checks_grace}" "${repair_cap}" "${mark_ready}"
  printf 'def verify_context: "%s"; def branch_prefix: "%s"; def permanent: "%s"; def pr_heads: {%s}; def marker_heads: {%s};\n%s\n%s\n' \
    "${verify_context}" "${branch_prefix}" "${permanent}" "${2:-}" "${3:-}" "${bot}"$'\n'"${rules}" "$1"
}

err="$(mktemp)" || fail "mktemp failed"
trap 'rm -f "${err}"' EXIT

# Prints the GraphQL response $1 with every commit of each open pull request in it, reading the pages before the first.
# A page that cannot be read fails, so no repair cap is decided from part of the commits.
all_commits() {
  local response="$1" at number cursor page
  while true; do
    at="$(jq -c 'first(paths(objects | .state? == "OPEN" and .commits?.pageInfo?.hasPreviousPage == true)) // empty' \
      <<<"${response}")" || fail "commits unreadable"
    [[ -n "${at}" ]] || break
    IFS=$'\t' read -r number cursor < <(jq -r --argjson at "${at}" \
      'getpath($at) | "\(.number)\t\(.commits.pageInfo.startCursor)"' <<<"${response}")
    [[ "${number}" =~ ^[1-9][0-9]*$ && -n "${cursor}" && "${cursor}" != null ]] || fail "commits unreadable"
    page="$(gh_read api graphql -f query="${commits_query}" -F owner="${repo%/*}" -F repo="${repo#*/}" \
      -F number="${number}" -f before="${cursor}" --jq '.data.repository.pullRequest.commits' 2>"${err}")" ||
      fail "commits read on PR #${number} failed: $(head -n1 "${err}")"
    # A page that is not a list of commits, is empty although the read advertised earlier commits, or does not move back from the cursor, would end or repeat the read on part of the commits.
    jq -e --arg cursor "${cursor}" '(.nodes | type) == "array" and (.nodes | length) > 0 and (.pageInfo.hasPreviousPage | type) == "boolean"
      and (.pageInfo.hasPreviousPage == false or ((.pageInfo.startCursor | type) == "string" and .pageInfo.startCursor != $cursor))' \
      <<<"${page}" >/dev/null 2>&1 || fail "commits page on PR #${number} unreadable"
    # The page is read from a descriptor, since a page of 50 commits can exceed the limit of one argument.
    response="$(jq -c --argjson at "${at}" --slurpfile page <(printf '%s' "${page}") '
      setpath($at + ["commits"];
        getpath($at).commits
        | .nodes = (($page[0].nodes // []) + .nodes) | .pageInfo = $page[0].pageInfo)' <<<"${response}")" ||
      fail "commits on PR #${number} unreadable"
  done
  printf '%s' "${response}"
}

# Prints the GraphQL response $1 with every check of each commit in it, reading the pages after the first.
# A page that cannot be read fails, so no action is decided from part of the checks.
all_checks() {
  local response="$1" at oid cursor page
  while true; do
    at="$(jq -c 'first(paths(objects | .statusCheckRollup?.contexts.pageInfo.hasNextPage == true)) // empty' \
      <<<"${response}")" || fail "checks unreadable"
    [[ -n "${at}" ]] || break
    IFS=$'\t' read -r oid cursor < <(jq -r --argjson at "${at}" \
      'getpath($at) | "\(.oid)\t\(.statusCheckRollup.contexts.pageInfo.endCursor)"' <<<"${response}")
    [[ "${oid}" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ && -n "${cursor}" && "${cursor}" != null ]] || fail "checks unreadable"
    page="$(gh_read api graphql -f query="${checks_query}" -F owner="${repo%/*}" -F repo="${repo#*/}" \
      -f oid="${oid}" -f after="${cursor}" --jq '.data.repository.object.statusCheckRollup.contexts' 2>"${err}")" ||
      fail "checks read on ${oid} failed: $(head -n1 "${err}")"
    # A page that is not a list of checks, is empty although the read advertised later checks, or does not move on from the cursor, would end or repeat the read on part of the checks.
    jq -e --arg cursor "${cursor}" '(.nodes | type) == "array" and (.nodes | length) > 0 and (.pageInfo.hasNextPage | type) == "boolean"
      and (.pageInfo.hasNextPage == false or ((.pageInfo.endCursor | type) == "string" and .pageInfo.endCursor != $cursor))' \
      <<<"${page}" >/dev/null 2>&1 || fail "checks page on ${oid} unreadable"
    response="$(jq -c --argjson at "${at}" --argjson page "${page:-null}" '
      setpath($at + ["statusCheckRollup", "contexts"];
        getpath($at).statusCheckRollup.contexts
        | .nodes += ($page.nodes // []) | .pageInfo = $page.pageInfo)' <<<"${response}")" ||
      fail "checks on ${oid} unreadable"
  done
  printf '%s' "${response}"
}

# Read 1: the Epic.
epic_response="$(gh_read api graphql -f query="${epic_query}" -F owner="${repo%/*}" -F repo="${repo#*/}" -F epic="${epic}" \
  2>"${err}")" || fail "Epic read failed: $(head -n1 "${err}")"
# One jq run prints what every later step reads of the Epic: its lines, the facts of its Issues, and the field of each open one in read 2.
# The programs of the one jq run per answer are variables, because bash 3.2 misreads such quotes inside nested command substitutions.
epic_program='epic_lines, (epic_facts
    | "facts\t\(tojson)",
      (to_entries[] | select(.value.state == "OPEN")
        | "field\tissue_\(.key): ref(qualifiedName: \"refs/heads/\(branch_prefix)\(.key)\") { target { oid } associatedPullRequests(states: OPEN, first: 100, orderBy: {field: CREATED_AT, direction: DESC}) { nodes { number headRefOid headRefName headRepository { nameWithOwner } baseRepository { nameWithOwner } } } }"))'
epic_lines="$(jq -r "$(program "${epic_program}")" <<<"${epic_response}" 2>"${err}")" ||
  fail "Epic read failed: $(head -n1 "${err}")"

issues=()
closed=" "
titles=""
default_name=""
epic_facts=""
branch_fields=""
while IFS=$'\t' read -r kind a b c; do
  case "${kind}" in
  default) default_name="${a}" ;;
  issue)
    [[ "${b}" =~ ^(OPEN|CLOSED)$ ]] || fail "unknown state of Issue #${a}: ${b}"
    issues+=("${a}")
    [[ "${b}" != CLOSED ]] || closed+="${a} "
    titles+="${a}"$'\t'"${c}"$'\n'
    ;;
  facts) epic_facts="${a}" ;;
  field) branch_fields+="${a}"$'\n' ;;
  *) fail "unexpected Epic read line: ${kind}" ;;
  esac
done <<<"${epic_lines}"
[[ "${default_name}" =~ ^[A-Za-z0-9._/-]+$ ]] || fail "default branch unreadable"

# Prints $1 in single quotes, so a shell reads it back unchanged in any locale.
shell_quote() {
  local q="'\\''"
  printf "'%s'" "${1//\'/${q}}"
}

# Prints out's lines with a fourth field and a fifth. The fourth is the oe start command for an action that starts an agent,
# the oe hold command for hold, the oe question command that records the person's answer for wait-answer, and nothing otherwise.
# The fifth is the Issue's title, so the session can name the Issue to the person with a link.
# A command is complete and quoted, so a session that lost SKILL.md can run it as printed.
# The answer command ends in <reply>, which the session replaces with the person's reply, quoted.
with_commands() {
  local n action reason cause command title lines=""
  while IFS=$'\t' read -r n action reason cause; do
    [[ -n "${n}" ]] || continue
    # A command runs as printed, so a line that is not exactly what classify writes fails the read instead.
    [[ "${n}" =~ ^[1-9][0-9]*$ && "${action}" =~ ^[a-z-]+$ && "${cause}" =~ ^[a-z-]*$ ]] ||
      fail "unexpected line for Issue ${n}"
    case "${action}" in
    start-owner) command="bash $(shell_quote "${dir}/oe") start owner ${repo} ${n} $(shell_quote "${reason}")" ;;
    start-verifier) command="bash $(shell_quote "${dir}/oe") start verifier ${repo} ${n}" ;;
    hold) command="bash $(shell_quote "${dir}/oe") hold ${repo} ${n} $(shell_quote "${reason}") ${cause}" ;;
    wait-answer) command="bash $(shell_quote "${dir}/oe") question ${repo} ${n} --answer <reply>" ;;
    *) command="" ;;
    esac
    title="$(awk -F '\t' -v n="${n}" '$1 == n { print substr($0, length($1) + 2); exit }' <<<"${titles}")"
    lines+="$(printf '%s\t%s\t%s\t%s\t%s' "${n}" "${action}" "${reason}" "${command}" "${title}")"$'\n'
  done <<<"$1"
  printf '%s' "${lines}"
}

sorted=()
if [[ ${#issues[@]} -gt 0 ]]; then
  while read -r n; do
    sorted+=("${n}")
  done < <(printf '%s\n' "${issues[@]}" | sort -n -u)
fi

# Read 2: one batched read of the head of each open Issue branch, with its open pull requests, newest first.
# It never lists the repository's open pull requests, which would take one page per 100 of them.
# A merged PR that no answer released, and a closed PR whose head matches the Issue branch, can still decide an action, as oe-ready.jq's issue_state reads them,
# so the full Issue reads below provide those, and the branch heads here let the cache skip an unchanged Issue.
branch_refs='{}'
pulls=""
if [[ -n "${branch_fields}" ]]; then
  branch_query="$(printf "query IssueBranches(\$owner: String!, \$repo: String!) { repository(owner: \$owner, name: \$repo) {\n%s\n} }" \
    "${branch_fields%$'\n'}")"
  # The first line is the refs, and each later one an open pull request: the Issue's number, the head, and the pull request's number.
  # A pull request whose branch lives in a fork, or that merges into another repository, is never the Issue's.
  # shellcheck disable=SC2016 # The $ names are jq's.
  refs_program='.data.repository // {} | tojson, (("'"${repo}"'" | ascii_downcase) as $repo
      | to_entries[] | (.key | ltrimstr("issue_")) as $n | .value.associatedPullRequests.nodes[]?
      | select((.headRepository.nameWithOwner // "" | ascii_downcase) == $repo
        and (.baseRepository.nameWithOwner // "" | ascii_downcase) == $repo
        and .headRefName == "'"${branch_prefix}"'" + $n)
      | "\($n)\t\(.headRefOid)\t\(.number)")'
  branch_refs="$(gh_read api graphql -f query="${branch_query}" -F owner="${repo%/*}" -F repo="${repo#*/}" \
    --jq "${refs_program}" 2>"${err}")" || fail "branch head read failed: $(head -n1 "${err}")"
  [[ "${branch_refs}" != *$'\n'* ]] || pulls="${branch_refs#*$'\n'}"
  branch_refs="${branch_refs%%$'\n'*}"
fi

# Read 3 for the commit $1.
# Statuses come newest first, so the first verdict status that is not pending is the latest verdict.
# It sets verdict and verdict_at to the latest verdict and its time, or none and empty,
# and verdicts to every verdict status that is not pending, newest first, because a re-run request makes the older ones count as none.
read_verdicts() {
  local sha="$1" states state at
  states="$(verify_statuses gh_read "${repo}" "${sha}" 2>"${err}")" ||
    fail "status read for ${sha} failed: $(head -n1 "${err}")"
  verdict=none
  verdict_at=""
  verdicts=""
  while IFS=$'\t' read -r state at _; do
    [[ -n "${state}" ]] || continue
    [[ "${state}" =~ ^(success|failure|error)$ ]] || fail "unknown status state on ${sha}: ${state}"
    [[ "${at}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?Z$ ]] || fail "unreadable status time on ${sha}: ${at}"
    [[ "${verdict}" != none ]] || { verdict="${state}" && verdict_at="${at}"; }
    verdicts+="{state: \"${state}\", at: \"${at}\"},"
  done <<<"${states}"
}

# Reads 3 and 4 for each head.
pr_heads=""
heads=""
while IFS=$'\t' read -r n sha pr; do
  [[ -n "${n}" ]] || continue
  [[ "${n}" =~ ^[1-9][0-9]*$ && "${sha}" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ && "${pr}" =~ ^[1-9][0-9]*$ ]] || fail "pull request list unreadable"
  [[ " ${sorted[*]-} " == *" ${n} "* ]] || continue
  read_verdicts "${sha}"
  pushed="$(pushed_at gh_read "${repo}" "${branch_prefix}${n}" "${sha}" 2>"${err}")" ||
    fail "activity read for ${branch_prefix}${n} failed: $(head -n1 "${err}")"
  pr_heads+="\"${sha}\": {verdicts: [${verdicts%,}], pushed: ${pushed:-null}},"
  heads+="${n}"$'\t'"${sha}"$'\t'"${pr}"$'\t'"${verdict}"$'\t'"${verdict_at}"$'\n'
done <<<"${pulls}"

# Prints what an open Issue's action rests on, as one line of JSON, with the light read of its open pull request, read 6, when it has one.
# It prints the same line while nothing has changed that the action rests on, except a time that decides it.
facts_of() {
  local n="$1" sha pr verdict verdict_at light="null"
  IFS=$'\t' read -r sha pr verdict verdict_at < <(awk -F '\t' -v n="${n}" '$1 == n { print $2 "\t" $3 "\t" $4 "\t" $5 }' <<<"${heads}")
  if [[ -n "${sha}" ]]; then
    light="$(gh_read api graphql -f query="${head_query}" -F owner="${repo%/*}" -F repo="${repo#*/}" -F number="${pr}" --jq '.data.repository.pullRequest
      | {updatedAt, mergeable, isDraft, threads: [.reviewThreads.nodes[] | [.isResolved, .isOutdated]], checks: .commits.nodes[0].commit.statusCheckRollup.state}' \
      2>"${err}")" || fail "pull request #${pr} read failed: $(head -n1 "${err}")"
  fi
  # One jq run builds the whole line, since a version manager's shim can make each jq start take a large part of a second.
  jq -c --arg n "${n}" --arg sha "${sha}" --arg verdict "${verdict}" --arg verdict_at "${verdict_at}" --argjson light "${light}" \
    '{epic: .[$n], head: (if $sha == "" then null else {sha: $sha, verdict: $verdict, verdict_at: $verdict_at, light: $light} end)}' \
    <<<"${epic_facts}" || fail "the facts of Issue #${n} are unreadable"
}

# Read 3 for a Verifier marker's SHA $1 that is no open pull request head, since pr_heads holds no verdict of it and the marker gives its result from that verdict.
# It sets marker_sha to $1, marker_heads to the SHA's entry in the form of pr_heads, and marker_facts to its latest verdict as JSON for the cache.
# For an empty $1, or a SHA in pr_heads, it reads nothing and leaves marker_heads and marker_facts empty.
read_marker_sha() {
  marker_sha="$1"
  marker_heads=""
  marker_facts=""
  [[ "$1" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ && "${pr_heads}" != *"\"$1\": "* ]] || return 0
  read_verdicts "$1"
  marker_heads="\"$1\": {verdicts: [${verdicts%,}]}"
  marker_facts="$(jq -cn --arg sha "$1" --arg verdict "${verdict}" --arg verdict_at "${verdict_at}" \
    '{sha: $sha, verdict: $verdict, verdict_at: $verdict_at}')" || fail "statuses of $1 unreadable"
}

# What the steps of read 5 ask of an Issue's answer, one per line: the number of comments when the answer holds fewer,
# whether commits or checks have more pages, and the SHA of a Verifier's working marker.
issue_program='if (.data.repository.issue | type) != "object" then empty else
  (try (.data.repository.issue.comments | if .totalCount > (.nodes | length) then .totalCount else "" end) catch "unreadable"),
  any(.. | objects; .state? == "OPEN" and .commits?.pageInfo?.hasPreviousPage == true),
  (try any(.. | objects; .statusCheckRollup?.contexts.pageInfo.hasNextPage == true) catch true),
  (try (.data.repository.issue.body // "" | working_marker | if .role == "verifier" then .sha else "" end) catch "unreadable")
end'
# The line of an Issue and, for the cache, the entry that holds it.
# shellcheck disable=SC2016 # The $ names are jq's.
line_program='classify as $line | $line, if $facts == null or ($facts.head != null and $facts.head.light.checks !=
    # The pull request of the light read is the newest open one of this repository, as issue_state picks it.
    ([.data.repository.pullRequests.nodes[] | select(.state == "OPEN" and .isCrossRepository == false)]
      | first | .headRef.target.statusCheckRollup.state)) then empty else
  {key: $key, scope: $scope, facts: ($facts + {marker: $marker}), line: $line, deadline: next_deadline, branch_oid: .data.repository.ref.target.oid}
end'

# Read 5: each Issue, classified by oe-ready.jq.
# A closed Issue is done without a read, which is what classify gives it.
out=""
for n in ${sorted[@]+"${sorted[@]}"}; do
  if [[ "${closed}" == *" ${n} "* ]]; then
    out+="${n}"$'\t'done$'\t'closed$'\n'
    continue
  fi
  facts=""
  read_marker_sha ""
  if [[ -n "${cache}" ]]; then
    facts="$(facts_of "${n}")" || exit 1
    # A cached line that rests on the verdict of a Verifier marker's SHA that is no open pull request head holds only while that verdict is unchanged.
    if [[ -f "${cache}/${n}.json" ]]; then
      read_marker_sha "$(jq -r '.facts.marker.sha // empty' "${cache}/${n}.json" 2>/dev/null)"
    fi
    if [[ -f "${cache}/${n}.json" ]] &&
      line="$(jq -r --argjson facts "${facts}" --argjson marker "${marker_facts:-null}" \
        --argjson now "${now}" --arg key "${rules_key}" --arg scope "${cache_scope}" \
        --argjson refs "${branch_refs}" --arg ref "issue_${n}" '
        select(.key == $key and .scope == $scope and .facts == ($facts + {marker: $marker}) and (.deadline == null or $now < .deadline)
          and ($facts.head.light.checks | . != "FAILURE" and . != "ERROR")
          and ($refs | has($ref)) and .branch_oid == $refs[$ref].target.oid) | .line' "${cache}/${n}.json" 2>/dev/null)" &&
      [[ -n "${line}" ]]; then
      out+="${line}"$'\n'
      continue
    fi
  fi
  response="$(gh_read api graphql -f query="${issue_query}" -F owner="${repo%/*}" -F repo="${repo#*/}" -F num="${n}" \
    -f branch="${branch_prefix}${n}" -f ref="refs/heads/${branch_prefix}${n}" 2>"${err}")" ||
    fail "Issue #${n} read failed: $(head -n1 "${err}")"
  # An answer with no Issue in it would classify nothing, so the Issue's line would go missing instead of failing the read.
  {
    read -r total
    read -r more_commits
    read -r more_checks
    read -r sha
  } < <(jq -r "$(program "${issue_program}")" <<<"${response}" 2>/dev/null) || fail "Issue #${n} read returned no data"
  # Every comment decides the Issue, so comments older than the last 100 are read too.
  # A read that holds fewer comments than the Issue read counted is cut short, so no action is decided from part of them.
  [[ "${total}" != unreadable ]] || fail "the comments of Issue #${n} are unreadable"
  if [[ -n "${total}" ]]; then
    comments="$(read_issue_comments "${repo}" "${n}" 2>"${err}")" ||
      fail "reading the comments of Issue #${n} failed: $(head -n1 "${err}")"
    [[ "$(jq length <<<"${comments}")" -ge "${total}" ]] ||
      fail "the read of every comment of Issue #${n} holds fewer than its ${total} comments"
    response="$(jq -c --slurpfile comments <(printf '%s' "${comments}") \
      '.data.repository.issue.comments.nodes = $comments[0]' <<<"${response}")" ||
      fail "the comments of Issue #${n} are unreadable"
  fi
  if [[ "${more_commits}" == true ]]; then response="$(all_commits "${response}")" || exit 1; fi
  if [[ "${more_commits}${more_checks}" == *true* ]]; then response="$(all_checks "${response}")" || exit 1; fi
  [[ "${sha}" == "${marker_sha}" ]] || read_marker_sha "${sha}"
  line="$(jq -r --arg key "${rules_key}" --arg scope "${cache_scope}" --argjson facts "${facts:-null}" --argjson marker "${marker_facts:-null}" \
    "$(program "${line_program}" "${pr_heads%,}" "${marker_heads}")" <<<"${response}" 2>"${err}")" ||
    fail "Issue #${n} read failed: $(head -n1 "${err}")"
  # The second line, the cache entry, is missing when the head's checks changed between the light read and this one.
  if [[ "${line}" == *$'\n'* ]]; then
    cached="${line#*$'\n'}"
    line="${line%%$'\n'*}"
    # The entry is written aside and renamed, so a run alongside never reads half of it.
    # A sandbox that denies writes outside the workspace must still get the actions, so a cache that cannot be written only costs reads.
    entry=""
    if ! { mkdir -p "${cache}" && entry="$(mktemp "${cache}/.${n}.json.XXXXXX")" &&
      printf '%s\n' "${cached}" >"${entry}" &&
      mv -f "${entry}" "${cache}/${n}.json"; } 2>/dev/null; then
      [[ -z "${entry}" ]] || rm -f "${entry}"
      echo "oe ready: cannot write the cache ${cache}; reading every open Issue" >&2
      cache=""
    fi
  fi
  out+="${line}"$'\n'
done
with_commands "$(printf '%s' "${out}" | sort -t $'\t' -k1,1n)"
