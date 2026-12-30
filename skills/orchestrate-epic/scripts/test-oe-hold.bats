#!/usr/bin/env bats
# Tests for oe hold.
#
# - The tests run on the state that testdata/record-helpers.bash describes.
# - The text of each cause is read from the function in oe-hold.sh, so the 18 texts need no run of the script each.
# - What oe ready makes of a hold is what testdata/ready-decisions.jq covers, and the command it prints for one is what test-oe-ready.bats covers.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  # shellcheck source=skills/orchestrate-epic/scripts/testdata/record-helpers.bash
  source "${BATS_TEST_DIRNAME}/testdata/record-helpers.bash"
  records_setup
  github <<<'{"issues": [{"number": 5, "branch": true}, {"number": 6, "branch": true}, {"number": 7, "branch": true}]}'
}

# Holds Issue $1 with the reason $2, and the cause $3 when given.
hold() {
  run --separate-stderr bash "${BATS_TEST_DIRNAME}/oe-hold.sh" o/r "$@"
}

@test "a hold is one marked comment with its reason, and with the text of its cause when it has one" {
  hold 5 "PR #50 was closed without merging"

  [ "${status}" -eq 0 ]
  [ "${output}" = $'hold\thttps://github.com/o/r/issues/5#issuecomment-1' ]
  [ "$(comment_count 5)" -eq 1 ]
  [ "$(last_comment 5)" = "<!-- oe:hold -->
### The orchestrate-epic session holds this Issue for the person

PR #50 was closed without merging

---
Answer in the orchestrate-epic session's conversation. The session records the answer, and the next agent reads it and resumes the work." ]

  hold 6 "PR #60 was closed without merging" pr-closed
  [ "${status}" -eq 0 ]
  holds "$(last_comment 6)" "

PR #60 was closed without merging

Decide whether work on this Issue continues.
You can: delete the Issue branch or reopen the PR on GitHub, then reply in the session to continue; or close the Issue as not planned on GitHub.

---
"

  reader ja
  hold 7 "PR #70 was closed without merging"
  [ "${status}" -eq 0 ]
  [ "$(last_comment 7 | sed -n 2p)" = "### orchestrate-epicのセッションがこのIssueを人の判断待ちにしました" ]
}

@test "hidden lines name the session and its harness as far as known, then the merged PR when the reason is exactly its merge" {
  CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=ses-1 hold 5 "PR #50 merged; the Issue is still open"
  [ "${status}" -eq 0 ]
  [ "$(last_comment 5 | sed -n 1,4p)" = "<!-- oe:hold -->
<!-- session=ses-1 harness=claude -->
<!-- pr=50 -->
### The orchestrate-epic session holds this Issue for the person" ]

  # A session ID that could break the line is left out, and a reason that says more names no PR.
  DSH_SESSION_ID='x -->' hold 6 "PR #50 merged; the Issue is still open; PR #51 was closed without merging"
  [ "${status}" -eq 0 ]
  [ "$(last_comment 6 | sed -n 1,3p)" = "<!-- oe:hold -->
<!-- harness=dsh -->
### The orchestrate-epic session holds this Issue for the person" ]

  # A harness that oe does not know leaves the session ID alone.
  CODEX_THREAD_ID=thread-1 hold 7 "reason"
  [ "${status}" -eq 0 ]
  [ "$(last_comment 7 | sed -n 2p)" = "<!-- session=thread-1 -->" ]
}

@test "an empty reason, a bad argument, or a cause it does not know writes nothing and exits 2, and a failed write exits 1" {
  hold 5 "  "
  [ "${status}" -eq 2 ]
  hold five "reason"
  [ "${status}" -eq 2 ]
  hold 5 "reason" unknown-cause
  [ "${status}" -eq 2 ]

  GH_FAIL="/comments" hold 5 "reason"
  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  [ "$(comment_count 5)" -eq 0 ]
}

@test "each cause says what the person decides and what they can do, in English and in Japanese" {
  eval "$(sed -n '/^hold_text() {$/,/^}$/p' "${BATS_TEST_DIRNAME}/oe-hold.sh")"
  causes=0
  while IFS='|' read -r cause decision can; do
    echo "${cause}: $(hold_text en "${cause}")"
    [ "$(hold_text en "${cause}")" = "${decision}
${can}" ]
    [ "$(hold_text ja "${cause}" | grep -cE '^(判断すること|できること): .')" -eq 2 ]
    causes=$((causes + 1))
  done <<'CAUSES'
pr-closed|Decide whether work on this Issue continues.|You can: delete the Issue branch or reopen the PR on GitHub, then reply in the session to continue; or close the Issue as not planned on GitHub.
pr-merged|Decide whether the merge completed the Issue.|You can: close the Issue on GitHub; or, to continue the remaining work, delete the Issue branch if it holds nothing newer than the merge, then reply in the session.
dependency-dropped|Decide how to go on without the dropped dependency.|You can: replace or remove the dependency on GitHub, then reply in the session.
owner-no-result|Decide who continues the work.|You can: reply in the session to have an agent try again; delete the Issue branch on GitHub, then reply in the session to start over; or finish the work yourself on GitHub, without replying in the session.
verifier-no-result|Decide how to finish the verification.|You can: ask in the session to have the same commit judged again; reply in the session to have an agent investigate or change the work; or take over the PR on GitHub, without replying in the session.
repair-cap|Decide who repairs the PR, or whether to start over.|You can: reply in the session to allow another repair; delete the Issue branch on GitHub, then reply in the session to start over; or take over the PR on GitHub, without replying in the session.
no-checks|Decide who fixes the missing checks.|You can: reply in the session to have an agent investigate; get the checks to run on GitHub, then ask in the session to have the same commit judged; or take over the PR on GitHub, without replying in the session.
verify-failed|Decide how to address the failed verification.|You can: reply in the session to have an agent address the failed criteria; ask in the session to have the same commit judged again; or take over the PR on GitHub, without replying in the session.
verified-draft|Decide what the draft PR still needs.|You can: reply in the session to have an agent do the remaining work; ask in the session to have the same commit judged again; or mark the PR ready for review and merge it on GitHub, without replying in the session.
CAUSES

  [ "${causes}" -eq 9 ]
  run hold_text en unknown-cause
  [ "${status}" -eq 1 ]
}
