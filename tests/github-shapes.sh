#!/usr/bin/env bash
# Checks that the fake GitHub of the orchestrate-epic suites still answers in the shape the real one does.
# Usage: tests/github-shapes.sh
#
# - Runs the same reads against the real GitHub, through the gh on PATH, and against testdata/fake-gh.sh, then compares the shapes.
# - The reads run the .graphql files and the functions of oe-config.sh that oe itself runs. They only read.
# - Most items read are finished ones of this repository, named below by number, so their answers no longer change.
#   github-shapes-state.jq gives the fake the same numbers.
# - GitHub deletes checks and commit statuses, after at most 90 days in a public repository. The reads that need them take the newest
#   merged pull request of an Issue branch that still holds them, as sample in github-shapes.jq picks it, and the fake answers for its own.
# - Prints one line per difference: the read, the path, and what differs. No line holds a value from an answer.
# - github-shapes.jq holds the rules, and github-shapes-known.tsv the places that no finished item can fill.
#
# Not compared, because no finished item answers them or oe names them only inside a script: the batched read of Issue branches,
# the open pull requests of a branch, the repository, the user, the installation, the rate limit, what pr-owner's context.sh reads of its pull request and its checks, and every write.
#
# | Exit | Meaning |
# |---|---|
# | 0 | The shapes match |
# | 1 | A shape differs, or a place could not be compared |
# | 2 | A read failed, its answer lacks what a later read needs, or no recent pull request holds the checks |
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
scripts="${here}/../skills/orchestrate-epic/scripts"
# shellcheck source=skills/orchestrate-epic/scripts/oe-config.sh
source "${scripts}/oe-config.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

# save <gh arguments>...: runs the read without its --jq filter and saves the answer for the read ${read} on the side ${side}.
# A read with no ${kind} is not compared.
# A failure prints the name of the read and the HTTP status only, since the log of a public repository is public.
save() {
  local args=() status
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --jq) shift ;;
    --paginate) ;;
    *) args+=("$1") ;;
    esac
    shift
  done
  if ! "${gh}" "${args[@]}" >"${work}/answer" 2>"${work}/error"; then
    status="$(grep -oE 'HTTP [0-9]{3}' "${work}/error" | head -n 1)" || true
    echo "error: the read ${read} failed on ${side}${status:+: ${status}}" >&2
    exit 2
  fi
  [[ -n "${kind}" ]] || return 0
  jq -c --arg read "${read}" --arg kind "${kind}" '{read: $read, kind: $kind, answer: .}' "${work}/answer" >>"${work}/${side}"
}
gh_read() { save "$@"; }

# query <file> <gh arguments>...: runs the production query file oe-ready-<file>.graphql.
query() {
  local file="$1"
  shift
  read="${file}" kind=graphql
  save api graphql -f query="$(<"${scripts}/oe-ready-${file}.graphql")" -F owner="${repo%/*}" -F repo="${repo#*/}" "$@"
}

issue() {
  query issue -F num="$1" -f branch="${branch_prefix}$1" -f ref="refs/heads/${branch_prefix}$1"
}

# answered <filter>: applies the filter to the answer just read.
answered() {
  jq -er "$1" "${work}/answer" 2>/dev/null || {
    echo "error: the read ${read} on ${side} holds nothing at $1" >&2
    exit 2
  }
}

# read_side <real|fake> <gh command> <repository> <cursor of the first check> <Issue> <pull request> <cursor of its last commit>:
# runs every read on one side. The last three name the sample whose checks and statuses are read.
read_side() {
  local side="$1" gh="$2" repo="$3" first="$4" issue="$5" pull="$6" last="$7" read="" kind="" sha cursor
  # An Epic whose children were blocked, with completed and not planned blockers.
  query epic -F epic=325
  # Children with a blocker, with reviews and review threads, with checks, and with more commits than one read holds.
  issue 328
  issue 1223
  issue "${issue}"
  sha="$(answered '.data.repository.pullRequests.nodes[0].headRefOid')"
  query checks -f oid="${sha}" -f after="${first}"
  issue 1176
  cursor="$(answered '.data.repository.pullRequests.nodes[0].commits.pageInfo.startCursor')"
  query commits -F number=1190 -f before="${cursor}"
  # The commits before that cursor were never checked, and those of this pull request were.
  query commits -F number="${pull}" -f before="${last}"
  query head -F number=1303
  query head -F number="${pull}"

  kind=rest
  read=comments
  read_issue_comments "${repo}" 1223 >/dev/null || exit 2
  read=issue_rest
  save api "repos/${repo}/issues/1223"
  read=pull_rest
  save api "repos/${repo}/pulls/${pull}"
  sha="$(answered .head.sha)"
  read=commit
  save api "repos/${repo}/commits/${sha}"
  read=statuses
  verify_statuses save "${repo}" "${sha}"
  read=activity
  pushed_at save "${repo}" "${branch_prefix}${issue}" "${sha}"
}

export OE_GITHUB="${work}/state.json"
jq -n -f "${here}/testdata/github-shapes-state.jq" >"${OE_GITHUB}"
read_side fake "${scripts}/testdata/fake-gh.sh" o/r 0 1223 1303 4

# shellcheck disable=SC2016 # The $ names are GraphQL's.
recent='query($owner: String!, $repo: String!) { repository(owner: $owner, name: $repo) {
  pullRequests(first: 50, states: MERGED, orderBy: {field: UPDATED_AT, direction: DESC}) { nodes { number headRefName
    commits(last: 10) { totalCount nodes { commit { statusCheckRollup { contexts(first: 100) { nodes { __typename } } } } } } } } } }'
side=real gh=gh read=recent kind=""
save api graphql -f query="${recent}" -F owner=maro114510 -F repo=skills
read -r issue pull last < <(jq -r -L "${here}" --arg prefix "${branch_prefix}" 'include "github-shapes"; sample($prefix)' "${work}/answer") || {
  echo "error: no merged pull request among the latest 50 holds the checks and statuses to compare" >&2
  exit 2
}
# GitHub's cursors are the position in Base64, 1 for the first.
read_side real gh maro114510/skills MQ "${issue}" "${pull}" "$(printf %s "${last}" | base64 | tr -d =)"

jq -nr -L "${here}" --rawfile known "${here}/testdata/github-shapes-known.tsv" --slurpfile real "${work}/real" --slurpfile fake "${work}/fake" '
  include "github-shapes";
  def reads: group_by(.read) | map({read: .[0].read, kind: .[0].kind, answers: map(.answer)});
  ($known | split("\n") | map(select(. != "" and (startswith("#") | not)) | split("\t") | {read: .[0], path: .[1]})) as $known
  | findings($real | reads; $fake | reads; $known) | "\(.read)\t\(.path)\t\(.finding)"' >"${work}/findings"
if [[ -s "${work}/findings" ]]; then
  cat "${work}/findings"
  exit 1
fi
echo "The shapes of $(jq -rs 'map(.read) | unique | length' "${work}/real") reads match."
