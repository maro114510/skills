#!/usr/bin/env bash
# oe verdict
#
# Writes a Verifier's verdict on the PR head SHA it checked, and its findings into one block in the PR body.
# The verdict is a commit status on that SHA, so a push leaves the new head without one and nothing else must reset it.
#
# Usage
#
#   oe verdict <owner/repo> <issue-number> <sha> success|failure < findings
#
# - The findings are read from stdin, one line per acceptance criterion, as pr-verify writes them.
#   A line holding `-> unconfirmed` names a criterion the Verifier could not observe.
# - The PR is the open PR from the Issue's branch in this repository.
# - When skills.bot is set, the worktree must carry the Bot identity and mint a Bot token before any GitHub call.
#
# Writes, in order
#
# 1. The findings block in the PR body, replacing any earlier one, so one block holds the latest verdict.
#    - It is folded, sits between the findings and findings-end markers at the body's end, and names the state and the SHA.
#    - It quotes each failed criterion of a failure and each unconfirmed criterion, in a fenced code block, so no line
#      renders as a task item, and with a word joiner after each `#` and `@` and inside an oe marker, so no closing
#      keyword links, no mention notifies, and no quoted end marker ends the block.
#    - Lines past findings_cap characters are cut whole, and the block says how many.
#    - A success with no unconfirmed criterion removes the block. A body left unchanged is not written.
# 2. The verify_context status on the SHA.
#    oe ready reads it as the verdict.
# 3. The PR's draft state, only for a success that verified something, as docs/design/orchestrate-epic.md Draft state says.
#    - The PR is marked ready for review when it is a draft whose head is still the SHA, this worktree's start ID, which oe worktree recorded, is the one
#      of the Issue's working marker, and the latest conversion to a draft in the PR's timeline is the one the marker
#      holds as drafted, or there is none. A marker that holds another start, or a conversion the person made, leaves the PR a draft.
#    - A step that fails, or is refused, is reported on stderr, never retried, and leaves the verdict standing and the PR a draft.
#    - With git config skills.oe.markReady set to false, as mark_ready_enabled in oe-config.sh reads it, no draft state changes.
#
# A success verdict whose findings hold no `-> [behavior]` or `-> [static]` line is still written as success,
# and its status description says "but nothing was verified". Refusing it would park the Issue.
# A success verdict's status description also says how many `-> unconfirmed` lines its findings hold, the cut ones
# included, so its check differs from a full success's. Every description stays under the 140 characters GitHub accepts.
#
# The findings go first, so a verdict never exists without its findings.
# Findings whose status write failed leave the SHA without a verdict, which oe ready treats as unverified.
# No PR comment is posted.
# Nothing is written on this host.
#
# Output
#
# - On success, one line holding verdict, the state, and the SHA, separated by tabs.
#
# Exit codes
#
# | Code | Meaning | Changed |
# |---|---|---|
# | 0 | The verdict was written | The PR body when its block changed, the status, and the PR's draft state when it was marked ready |
# | 1 | Bot authentication or a GitHub read or write failed | Nothing, or only the PR body when stderr says the status failed |
# | 2 | The arguments are invalid, or the findings are empty | Nothing |
# | 4 | The Issue's branch has no open PR, or its head is no longer the SHA | Nothing |
#
# A push between the head read and the status write leaves the status on the old SHA, which the new head never shows.
set -uo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-bot.sh"

usage() {
  echo "$1" >&2
  echo "Usage: oe verdict <owner/repo> <issue-number> <sha> success|failure < findings" >&2
  exit 2
}

fail() {
  echo "oe verdict: $1" >&2
  exit 1
}

[[ $# -eq 4 ]] || usage "Expected <owner/repo> <issue-number> <sha> success|failure"
[[ "$1" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "Invalid repository: $1"
[[ "$2" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Issue number: $2"
[[ "$3" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || usage "Invalid SHA, expected 40 or 64 hex digits: $3"
[[ "$4" == success || "$4" == failure ]] || usage "Invalid verdict, expected success or failure: $4"
repo="$1"
n="$2"
sha="$3"
state="$4"
branch="${branch_prefix}${n}"
# Characters of quoted findings the block holds, well under the 65536 GitHub allows in a PR body, so the rest of the body still fits.
findings_cap=20000
bot="$(bot_login)" || fail "Invalid git config skills.bot"
if [[ -n "$(bot_identity_login)" ]]; then
  bot_export_token "${repo}" || fail "cannot act as the Bot on ${repo}"
elif [[ -n "${bot}" ]]; then
  fail "git config skills.bot is set, but this worktree has no Bot identity; run from a Bot worktree"
fi

findings="$(cat)" || usage "Cannot read the findings from stdin"
[[ "${findings}" =~ [^[:space:]] ]] || usage "The findings on stdin are empty"

err="$(mktemp)" || fail "mktemp failed"
trap 'rm -f "${err}"' EXIT

found="$(open_pr_head "${repo}" "${branch}" 2>"${err}")" || fail "$(head -n1 "${err}")"
pr="${found%%$'\t'*}"
head="${found#*$'\t'}"

if [[ -z "${pr}" ]]; then
  echo "oe verdict: ${branch} has no open pull request on ${repo}, so nothing was written" >&2
  exit 4
fi
if [[ "${head}" != "${sha}" ]]; then
  echo "oe verdict: PR #${pr} head is ${head}, not ${sha}, so nothing was written" >&2
  exit 4
fi

body="$(gh api "repos/${repo}/pulls/${pr}" --jq '.body // ""' 2>"${err}")" ||
  fail "reading the body of PR #${pr} failed, so no verdict was written: $(head -n1 "${err}")"
updated="$(jq -rn --arg body "${body}" --arg findings "${findings}" --arg state "${state}" --arg sha "${sha}" \
  --arg start "$(record_marker findings)" --arg end "$(record_marker findings-end)" --argjson cap "${findings_cap}" '
  ($body | if test("\r\n") then "\r\n" else "\n" end) as $nl
  # The body without any earlier block. held is the text since a start marker, dropped only once its end marker
  # is read, so a start marker whose end marker is gone costs no text a person wrote.
  | (reduce ($body | split($nl)[]) as $line ({out: [], held: []};
      if $line == $start then .out += .held | .held = [$line]
      elif .held == [] then .out += [$line]
      elif $line == $end then .held = []
      else .held += [$line] end) | .out + .held | join($nl) | sub("\\s+$"; "")) as $rest
  | [$findings | split("\n")[] | sub("\r$"; "")
      | select(test("->\\s*unconfirmed([^[:alnum:]_]|$)") or ($state == "failure" and test("->\\s*failed:")))
      # Defangs what would take effect: a reference after a closing keyword, a mention, and an oe marker.
      | gsub("#(?<d>[0-9])"; "#\u2060\(.d)") | gsub("@(?<w>[A-Za-z0-9])"; "@\u2060\(.w)")
      | gsub("<!-- oe:"; "<!-- oe\u2060:")] as $lines
  | if $state == "success" and ($lines | length) == 0 then
      (if ($body | split($nl) | index([$start])) == null then $body else $rest end)
    else
      (reduce $lines[] as $line ({kept: [], size: 0, cut: 0};
        if .cut == 0 and .size + ($line | length) + 1 <= $cap then .kept += [$line] | .size += ($line | length) + 1
        else .cut += 1 end)) as $fit
      # A fence longer than any backtick run inside keeps every line, a task item included, as code.
      | ([$fit.kept[] | scan("`+") | length] | max // 0 | [., 2] | max + 1) as $width
      | ("`" * $width) as $fence
      | ([$start, "<details>", "<summary>Verifier \($state) on \($sha)</summary>", "", $fence]
          + $fit.kept + [$fence]
          + (if $fit.cut > 0 then ["", "\($fit.cut) more lines were cut to fit the PR body."] else [] end)
          + ["", "</details>", $end]) as $block
      | (if $rest == "" then [] else [$rest, ""] end) + $block | join($nl)
    end')" || fail "building the findings for PR #${pr} failed, so no verdict was written"
if [[ "${updated}" != "${body}" ]]; then
  gh api -X PATCH "repos/${repo}/pulls/${pr}" -f body="${updated}" --jq '.number' >/dev/null 2>"${err}" ||
    fail "writing the findings in the body of PR #${pr} failed, so no verdict was written: $(head -n1 "${err}")"
fi

description="Verifier ${state} on PR #${pr}"
verified=false
if [[ "${state}" == success ]]; then
  caveats=()
  if grep -Eq -- '->[[:space:]]*\[(behavior|static)\]' <<<"${findings}"; then
    verified=true
  else
    caveats+=("nothing was verified")
  fi
  # The same lines the block quotes, counted before the cap cuts any.
  unconfirmed="$(grep -Ec -- '->[[:space:]]*unconfirmed([^[:alnum:]_]|$)' <<<"${findings}")"
  if [[ "${unconfirmed}" -eq 1 ]]; then
    caveats+=("1 criterion is unconfirmed")
  elif [[ "${unconfirmed}" -gt 1 ]]; then
    caveats+=("${unconfirmed} criteria are unconfirmed")
  fi
  if [[ ${#caveats[@]} -eq 2 ]]; then
    description="${description}, but ${caveats[0]} and ${caveats[1]}"
  elif [[ ${#caveats[@]} -eq 1 ]]; then
    description="${description}, but ${caveats[0]}"
  fi
fi

gh api -X POST "repos/${repo}/statuses/${sha}" -f state="${state}" -f context="${verify_context}" \
  -f description="${description}" --jq '.state' >/dev/null 2>"${err}" ||
  fail "recorded the findings, but writing the ${verify_context} status on ${sha} failed: $(head -n1 "${err}")"

# Marks PR ${pr} ready for review when it is a draft that nobody but oe converted, and this worktree is the Verifier
# the working marker names. The verdict already stands, so every refusal and failure is reported and nothing is retried.
mark_pr_ready() {
  local read_pr is_draft node head_now gitdir own marker_rules issue_body marked marked_id drafted latest
  read_pr="$(gh api "repos/${repo}/pulls/${pr}" --jq '"\(.draft)\t\(.node_id)\t\(.head.sha)"' 2>"${err}")" || {
    echo "oe verdict: not marking PR #${pr} ready for review, because reading it failed: $(head -n1 "${err}")" >&2
    return 0
  }
  IFS=$'\t' read -r is_draft node head_now <<<"${read_pr}"
  [[ "${is_draft}" == true ]] || return 0
  if [[ "${head_now}" != "${sha}" ]]; then
    echo "oe verdict: not marking PR #${pr} ready for review, because its head is now ${head_now}, not ${sha}" >&2
    return 0
  fi
  gitdir="$(git rev-parse --absolute-git-dir 2>/dev/null)"
  own="$(cat "${gitdir}/oe-start-id" 2>/dev/null)"
  if ! [[ "${own}" =~ ^[0-9a-f]{32}$ ]]; then
    echo "oe verdict: not marking PR #${pr} ready for review, because this worktree records no start ID" >&2
    return 0
  fi
  marker_rules="$(bot_def)"$'\n'"$(marker_jq_prelude)"$'\n'"$(<"${dir}/oe-records.jq")"$'\n'"$(<"${dir}/oe-marker.jq")" || {
    echo "oe verdict: not marking PR #${pr} ready for review, because the rules for the working marker are unreadable" >&2
    return 0
  }
  issue_body="$(gh api "repos/${repo}/issues/${n}" --jq '.body // ""' 2>"${err}")" || {
    echo "oe verdict: not marking PR #${pr} ready for review, because reading Issue #${n} failed: $(head -n1 "${err}")" >&2
    return 0
  }
  marked="$(jq -nr --arg body "${issue_body}" --arg sha "${sha}" "${marker_rules}"$'\n''
    $body | working_marker | select(. != null and .role == "verifier" and .sha == $sha) | "\(.id // "")\t\(.drafted // "")"' 2>"${err}")" || {
    echo "oe verdict: not marking PR #${pr} ready for review, because reading the working marker of Issue #${n} failed: $(head -n1 "${err}")" >&2
    return 0
  }
  marked_id="${marked%%$'\t'*}"
  drafted="${marked#*$'\t'}"
  if [[ -z "${marked}" || "${marked_id}" != "${own}" ]]; then
    echo "oe verdict: not marking PR #${pr} ready for review, because the working marker of Issue #${n} does not hold this Verifier's start" >&2
    return 0
  fi
  # shellcheck disable=SC2016 # $id is a GraphQL variable, not a shell one
  latest="$(gh api graphql -f query='query($id: ID!) { node(id: $id) { ... on PullRequest { timelineItems(last: 1, itemTypes: [CONVERT_TO_DRAFT_EVENT]) { nodes { ... on ConvertToDraftEvent { createdAt } } } } } }' \
    -f id="${node}" --jq '.data.node.timelineItems.nodes[0].createdAt // empty' 2>"${err}")" || {
    echo "oe verdict: not marking PR #${pr} ready for review, because reading its timeline failed: $(head -n1 "${err}")" >&2
    return 0
  }
  if [[ -n "${latest}" && "${latest}" != "${drafted}" ]]; then
    echo "oe verdict: not marking PR #${pr} ready for review, because the person converted it to a draft at ${latest}" >&2
    return 0
  fi
  # shellcheck disable=SC2016 # $id is a GraphQL variable, not a shell one
  gh api graphql -f query='mutation($id: ID!) { markPullRequestReadyForReview(input: {pullRequestId: $id}) { pullRequest { number } } }' \
    -f id="${node}" >/dev/null 2>"${err}" ||
    echo "oe verdict: marking PR #${pr} ready for review failed: $(head -n1 "${err}")" >&2
}

if [[ "${verified}" == true ]] && mark_ready_enabled; then
  mark_pr_ready
fi
printf 'verdict\t%s\t%s\n' "${state}" "${sha}"
