#!/usr/bin/env bash
# context.sh
#
# Prints what an Owner needs to know of its Issue and its pull request, read from GitHub only. It writes nothing.
#
# Usage
#
#   context.sh <owner/repo> <issue-number>
#
# It runs from the Issue's worktree, whose git config skills.bot names the agents' own bot.
#
# Output
#
# One JSON object, then the log of the failed steps of each failed GitHub Actions job.
#
# | Field | Holds |
# |---|---|
# | pr | The number and head SHA of the open pull request from the Issue's branch in this repository, or null, which makes the task a new one |
# | records | The questions, holds, answers, and requests on the Issue, oldest first, each starting with its marker |
# | repairs | For a pull request, each item below that is present |
# | repairs.failed_checks | The checks that failed or were cancelled, without the verdict status, which is no check |
# | repairs.failure_verdict | The latest verdict on the head when it is a failure, with the failed lines of the findings block, or in unusable why the block has none for this head |
# | repairs.conflict | true when the pull request conflicts with its base |
# | repairs.changes_requested | The Changes requested reviews that ask for a change to the head |
# | repairs.review_threads | The threads that ask for a change since the head was pushed |
# | owner_notes | For a pull request, the text of the owner notes block in its body, or null |
#
# - oe-records.jq and oe-facts.jq in orchestrate-epic define who counts, and when a verdict, a review, or a thread asks for a change,
#   so an Owner acts on what oe ready started it for. No text by an author who does not count is printed, because it could carry instructions to the Owner.
# - A thread is chosen by its actual last comment, and only then loses the comments of authors who do not count.
#   It holds its last 20 comments, which always hold the last one, so older ones left out cut nothing short.
# - Anyone who can edit the pull request's body can change its blocks, so a findings block for another head, or one that is cut, gives no findings.
#
# Exit codes
#
# | Code | Meaning | Output |
# |---|---|---|
# | 0 | Every read succeeded | The context |
# | 1 | The worktree is on another branch, git config skills.bot is invalid, or a read failed or was cut short | Nothing |
# | 2 | The arguments are invalid | Nothing |
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 1
oe_dir="${here}/../../orchestrate-epic/scripts"
# shellcheck source-path=SCRIPTDIR/../../orchestrate-epic/scripts
source "${oe_dir}/oe-config.sh" || exit 1
# shellcheck source-path=SCRIPTDIR/../../orchestrate-epic/scripts
source "${oe_dir}/oe-bot.sh" || exit 1

usage() {
  echo "$1" >&2
  echo "Usage: context.sh <owner/repo> <issue-number>" >&2
  exit 2
}

fail() {
  echo "context: $1" >&2
  exit 1
}

[[ $# -eq 2 ]] || usage "Expected <owner/repo> <issue-number>"
[[ "$1" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "Invalid repository: $1"
[[ "$2" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Issue number: $2"
repo="$1"
issue="$2"
branch="${branch_prefix}${issue}"
current="$(git branch --show-current)" || fail "the current directory is in no worktree"
[[ "${current}" == "${branch}" ]] || fail "the worktree is on ${current:-no branch}, not ${branch}"

bot="$(bot_def)" || fail "git config skills.bot is invalid"
rules="$(cat "${oe_dir}"/{oe-records,oe-marker,oe-facts}.jq "${here}/context.jq")" || fail "cannot read the rules"
rules="${bot}"$'\n'"def verify_context: \"${verify_context}\"; $(marker_jq_prelude)"$'\n'"${rules}"

err="$(mktemp)" || fail "mktemp failed"
trap 'rm -f "${err}"' EXIT
read_failed() { fail "reading $1 failed: $(head -n1 "${err}")"; }

# shellcheck disable=SC2016 # The $ names are GraphQL's.
pull_query='query OwnerPull($owner: String!, $repo: String!, $number: Int!) { repository(owner: $owner, name: $repo) { pullRequest(number: $number) {
  number mergeable headRefOid body
  headRef { target { ... on Commit { committedDate } } }
  reviews(last: 100, states: [CHANGES_REQUESTED]) { totalCount nodes { authorAssociation author { login __typename } body submittedAt commit { oid } } }
  reviewThreads(last: 100) { totalCount nodes {
    isResolved isOutdated path line
    comments(last: 20) { nodes { authorAssociation author { login __typename } body createdAt } }
  } }
} } }'

comments="$(read_issue_comments "${repo}" "${issue}" 2>"${err}")" || read_failed "the comments of Issue #${issue}"
found="$(open_pr_head "${repo}" "${branch}" 2>"${err}")" || read_failed "the pull request of ${branch}"
pull=null statuses="" pushed=null checks='[]'
if [[ -n "${found}" ]]; then
  pr="${found%%$'\t'*}"
  pull="$(gh api graphql -f query="${pull_query}" -F owner="${repo%/*}" -F repo="${repo#*/}" -F number="${pr}" \
    --jq .data.repository.pullRequest 2>"${err}")" || read_failed "PR #${pr}"
  # An answer without the pull request would pass for a new task.
  head="$(jq -er .headRefOid <<<"${pull}" 2>"${err}")" || read_failed "PR #${pr}"
  statuses="$(verify_statuses gh "${repo}" "${head}" 2>"${err}")" || read_failed "the statuses of ${head}"
  pushed="$(pushed_at gh "${repo}" "${branch}" "${head}" 2>"${err}")" || read_failed "the pushes to ${branch}"
  # gh fails on a pull request that has no checks yet.
  checks="$(gh pr checks "${pr}" --repo "${repo}" --json name,bucket,description,link 2>"${err}")" ||
    { grep -q 'no checks reported on ' "${err}" && checks='[]'; } || read_failed "the checks of PR #${pr}"
fi

context="$({
  printf '%s\n' "${comments}" "${pull}" "${pushed:-null}" "${checks}"
  jq -Rn '[inputs | select(. != "") | split("\t") | {state: .[0], at: .[1]}]' <<<"${statuses}"
} | jq -s "${rules}"$'\n''{comments: .[0], pull: .[1], pushed: .[2], checks: .[3], statuses: .[4]} | context' 2>"${err}")" ||
  fail "the context is unreadable: $(head -n1 "${err}")"

jobs="$(jq -r '.repairs.failed_checks[]?.link | capture("/actions/runs/[0-9]+/job/(?<id>[0-9]+)").id' <<<"${context}")" ||
  fail "the failed checks are unreadable"
logs=""
for job in ${jobs}; do
  log="$(gh run view --job "${job}" --repo "${repo}" --log-failed 2>"${err}")" || read_failed "the log of job ${job}"
  logs+="== Log of the failed steps of job ${job}"$'\n'"${log}"$'\n'
done
printf '%s\n%s' "${context}" "${logs}"
