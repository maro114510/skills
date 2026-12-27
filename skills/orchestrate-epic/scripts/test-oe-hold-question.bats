#!/usr/bin/env bats
# Tests for a hold as a question, through the commands that oe ready prints: oe hold writes it, oe ready shows it, and oe question records the reply.
#
# - Each test writes the GitHub state it needs as JSON, then runs oe against it, and changes the state as the person would on GitHub.
# - testdata/fake-gh.sh stands in for gh, answers every read from that state, and applies every write to it.
# - git config skills.lang sets the reader's language, through the environment, so the user's config never leaks in.
# - Every comment oe writes is by the OWNER at 08:00, and every test runs at 08:00.
# - The tests are grouped by cause, in the order of the table under Hold Questions in docs/design/orchestrate-epic.md.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  bats_require_minimum_version 1.5.0
  # oe ready keeps its cache here, so the cache never outlives a test.
  export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache"
  export OE_STATE_DIR="${BATS_TEST_TMPDIR}/state"
  oe="${BATS_TEST_DIRNAME}/oe"
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  printf '#!/usr/bin/env bash\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' "${BATS_TEST_DIRNAME}" >"${BATS_TEST_TMPDIR}/bin/gh"
  chmod +x "${BATS_TEST_TMPDIR}/bin/gh"
  export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
  export OE_GITHUB="${BATS_TEST_TMPDIR}/github.json"
  # 2027-01-15 08:00 UTC
  export OE_NOW=1800000000
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  unset OE_WORKTREE_ROOT
  cd "${BATS_TEST_TMPDIR}" || return 1
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=skills.lang GIT_CONFIG_VALUE_0=en
  # The harness running the tests sets its own session variables.
  unset OE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID OPENCODE_SESSION_ID CLAUDECODE
  # The head SHA fake-github.jq gives PR 50.
  pr50="$(printf 'b%.0s' {1..38})50"
  start_id=0123456789abcdef0123456789abcdef
}

# Saves GitHub with Issue 5 and the fields of the JSON object $1.
issue_5() {
  jq -n --argjson fields "$1" '{default_branch: {checks: {test: "success"}}, issues: [{number: 5} + $fields]}' >"${OE_GITHUB}"
}

# Changes Issue 5 in the saved GitHub state with the jq filter $1.
change_5() {
  jq ".issues[0] |= ($1)" "${OE_GITHUB}" >"${OE_GITHUB}.new" && mv "${OE_GITHUB}.new" "${OE_GITHUB}"
}

# Prints field $1 of the line oe ready gives Issue 5.
ready_field() {
  bash "${oe}" ready o/r 1 | cut -f"$1"
}

# Runs the command oe ready prints for the hold of Issue 5.
hold_5() {
  [ "$(ready_field 2)" = hold ] || return 1
  eval "$(ready_field 4)" >/dev/null
}

# Runs the reply command oe ready prints for Issue 5, with <reply> replaced by the arguments, as the session replaces it.
reply() {
  local command args
  command="$(ready_field 4)"
  args="$(printf '%q ' "$@")"
  eval "${command%<reply>}${args}"
}

# Prints the question the newest comment on Issue 5 stores, between its heading and its closing part.
stored_question() {
  last_comment | sed -e '1,/^### /d' -e '/^---$/,$d' | sed -e '1d' -e '$d'
}

# Prints the question oe ready shows for Issue 5, with its line breaks restored.
shown_question() {
  ready_field 3 | awk '{ gsub(/\\n/, "\n"); print }' | sed 1d
}

# Prints the letters of the options in the question on stdin, on one line.
letters() {
  sed -n 's/^- \([A-D]\)\. .*/\1/p' | tr -d '\n'
}

comment_count() {
  jq '.issues[0].comments // [] | length' "${OE_GITHUB}"
}

last_comment() {
  jq -r '.issues[0].comments | last | .body' "${OE_GITHUB}"
}

body_of_5() {
  jq -r '.issues[0].body // ""' "${OE_GITHUB}"
}

# Succeeds when the newest comment is an answer record holding the line $1, the Issue body holds it as a decision, and oe ready then gives the action $2.
answered_with() {
  [ "$(last_comment | sed -n 1p)" = "<!-- oe:answer -->" ] &&
    last_comment | grep -Fxq -- "$1" &&
    body_of_5 | grep -Fxq -- "  - $1" &&
    [ "$(ready_field 2)" = "$2" ]
}

# Succeeds when the last run exited with $1, said $2 on stderr, and left the hold the only comment and the Issue body $3, empty by default.
refused() {
  [ "${status}" -eq "$1" ] || return 1
  # shellcheck disable=SC2154 # run --separate-stderr sets stderr.
  case "${stderr}" in *"$2"*) ;; *) return 1 ;; esac
  [ "$(comment_count)" -eq "${comments_before}" ] && [ "$(body_of_5)" = "${body_before}" ]
}

# Runs reply with the arguments, noting what GitHub held before it for refused.
try_reply() {
  comments_before="$(comment_count)"
  body_before="$(body_of_5)"
  run --separate-stderr reply "$@"
}

# 3. The PR closed without merging

closed_pr() {
  issue_5 '{"branch": true, "pull_requests": [{"number": 50, "state": "closed", "opened": "07:10"}]}'
}

@test "the hold of a PR closed without merging is stored and shown as its decision with options A, B, and C" {
  closed_pr
  hold_5

  [ "$(stored_question)" = "Decision: The pull request closed without merging: should work on this Issue continue?

Context:
- Goal: finish this Issue with a pull request an engineer merges.
- Stage: the Issue branch still holds the work.
- Why now: PR #50 was closed without merging

Options:
- A. Start over
  - Delete the Issue branch on GitHub, then confirm here; an agent starts the work again.
- B. Stop work
  - Close the Issue as not planned; Issues that depend on it are then held.
- C. Continue the existing PR
  - Reopen that PR on GitHub, then confirm here; an agent continues on it." ]
  [ "$(last_comment | sed -n '/^---$/,$p')" = "---
Answer in the orchestrate-epic session's conversation, by an option's letter or in your own words." ]
  [ "$(shown_question)" = "$(stored_question)" ]
  [ "$(ready_field 4)" = "bash '${oe}' question o/r 5 --hold 1 --answer <reply>" ]
}

@test "the hold of a closed PR that cannot be reopened leaves option C out" {
  closed_pr
  change_5 '.pull_requests[0].not_reopenable = true'
  hold_5

  [ "$(stored_question | letters)" = AB ]
}

@test "starting over from a closed PR is recorded only once its branch is gone" {
  closed_pr
  hold_5

  try_reply A
  refused 4 "the Issue branch still exists"

  change_5 '.branch = false'
  reply A
  answered_with "A. Start over" start-owner
}

@test "stopping work on a closed PR writes no record, and the hold stays open" {
  closed_pr
  hold_5

  try_reply B
  refused 7 "Close the Issue as not planned"
  [ "$(ready_field 2)" = wait-answer ]
}

@test "continuing a closed PR is recorded only once that PR is open" {
  closed_pr
  hold_5

  try_reply C
  refused 4 "PR #50 is not open"

  change_5 '.pull_requests[0].state = "open"'
  reply C
  answered_with "C. Continue the existing PR" start-owner
}

@test "an option whose prerequisite is gone is shown as no longer available, keeps the other letters, and writes nothing" {
  closed_pr
  hold_5
  change_5 '.branch = false'

  [ "$(shown_question)" = "$(stored_question)
No longer available: C." ]
  try_reply C
  refused 4 "PR #50 is not open"
}

# 3. The PR merged with the Issue still open

merged_pr() {
  issue_5 '{"branch": true, "branch_sha": "'"${pr50}"'", "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}]}'
}

@test "the hold of a merged PR is stored with options A and B, and names the PR on a hidden line" {
  merged_pr
  [ "$(ready_field 4)" = "bash '${oe}' hold o/r 5 --cause pr-merged --options AB --merged-pr 50 'PR #50 merged; the Issue is still open'" ]
  hold_5

  [ "$(last_comment | sed -n 1,3p)" = "<!-- oe:hold -->
<!-- cause=pr-merged -->
<!-- pr=50 -->" ]
  [ "$(stored_question)" = "Decision: The pull request merged and the Issue is still open: did the merge complete it?

Context:
- Goal: finish this Issue with a pull request an engineer merges.
- Stage: the merged work is on the base branch.
- Why now: PR #50 merged; the Issue is still open

Options:
- A. Close the completed Issue
  - Close it on GitHub; Issues that depend on it can then start.
- B. Continue the remaining work
  - Delete the Issue branch if it is still at the merged PR's head, then confirm here." ]
}

@test "closing a completed Issue writes no record" {
  merged_pr
  hold_5

  try_reply A
  refused 7 "Close it on GitHub"
}

@test "continuing after a merge is recorded once the branch is gone, and releases the merged PR" {
  merged_pr
  hold_5

  try_reply B
  refused 4 "the Issue branch is still at the head of merged PR #50"

  change_5 '.branch = false'
  reply B
  answered_with "B. Continue the remaining work" start-owner
}

@test "continuing after a merge is recorded while the branch is at another head than the merged PR's" {
  merged_pr
  change_5 '.branch_sha = "3333333333333333333333333333333333333333"'
  hold_5

  reply B
  answered_with "B. Continue the remaining work" start-owner
}

@test "a merged PR's hold offers the new PR that opened while the hold waits, and records it with the guidance given" {
  merged_pr
  hold_5
  change_5 '.branch_sha = null | .pull_requests += [{number: 51, opened: "07:50", checks: {test: "success"}}]'

  [ "$(shown_question)" = "$(stored_question)
- C. Continue on the new PR #51
  - An agent continues on that PR, with any guidance you give." ]
  [ "$(ready_field 4)" = "bash '${oe}' question o/r 5 --hold 1 --new-pr 51 --answer <reply>" ]

  reply c "Keep the old file format"

  answered_with "C. Continue on the new PR #51" start-owner
  last_comment | grep -Fxq "Keep the old file format"
  body_of_5 | grep -Fxq "    Keep the old file format"
}

@test "the new PR's option writes nothing once another PR is the Issue's, or none is" {
  merged_pr
  hold_5
  change_5 '.branch_sha = null | .pull_requests += [{number: 51, opened: "07:50"}]'
  command="$(ready_field 4)"
  change_5 '.pull_requests[1].state = "closed" | .pull_requests += [{number: 52, opened: "07:55"}]'

  run --separate-stderr eval "${command%<reply>}C"

  [ "${status}" -eq 4 ]
  case "${stderr}" in *"PR #51 is no longer the Issue's open PR"*) ;; *) false ;; esac
  [ "$(comment_count)" -eq 1 ]
}

@test "the new PR's option is unknown while no PR opened after the merge" {
  merged_pr
  hold_5

  try_reply C
  refused 2 "no option C"
}

@test "a hold of a merged PR written with any other wording still ties to that PR" {
  merged_pr
  bash "${oe}" hold o/r 5 --cause pr-merged --options AB --merged-pr 50 "Wording nobody matches" >/dev/null
  change_5 '.branch = false'

  reply B

  [ "$(ready_field 2)" = start-owner ]
}

@test "a merged PR's hold in the old wording is shown and answered as before, and only an answer to it releases the PR" {
  merged_pr
  change_5 '.branch = false | .comments = [{by: "OWNER", at: "07:50", body: "<!-- oe:hold -->\n<!-- pr=50 -->\n### The orchestrate-epic session holds this Issue for the person\n\nPR #50 merged; the Issue is still open\n\n---\nAnswer in the session."}]'

  [ "$(shown_question)" = "PR #50 merged; the Issue is still open" ]
  reply "Continue the remaining work"

  answered_with "Continue the remaining work" start-owner
}

# 4. A dependency closed without completion

dropped_dependency() {
  issue_5 '{"branch": true, "blocked_by": [{"number": 3, "state": "completed"}, {"number": 4, "state": "not_planned"}]}'
}

@test "the hold of a dropped dependency is stored with options A and B" {
  dropped_dependency
  hold_5

  [ "$(last_comment | sed -n 2p)" = "<!-- cause=dependency-dropped dependencies=3,4 -->" ]
  [ "$(stored_question)" = "Decision: A dependency closed without being completed: how should this Issue go on?

Context:
- Goal: finish this Issue with a pull request an engineer merges.
- Stage: work waits for the Issues this one depends on.
- Why now: dependency #4 closed as not_planned

Options:
- A. Replace the dropped dependency
  - On GitHub, swap it for the Issue that will finish the prerequisite, then confirm here.
- B. Remove the dropped dependency
  - On GitHub, remove it if the prerequisite is no longer needed, then confirm here." ]
}

@test "replacing a dropped dependency is recorded only once it is gone and another one is there, which still blocks the Issue" {
  dropped_dependency
  hold_5

  try_reply A
  refused 4 "still depends on an Issue closed without being completed"

  change_5 '.blocked_by = [{number: 3, state: "completed"}]'
  try_reply A
  refused 4 "no new dependency"

  change_5 '.blocked_by += [{number: 6, state: "open"}]'
  reply A
  answered_with "A. Replace the dropped dependency" wait-dependencies
}

@test "removing a dropped dependency is recorded only once it is gone" {
  dropped_dependency
  hold_5

  try_reply B
  refused 4 "still depends on an Issue closed without being completed"

  change_5 '.blocked_by = []'
  reply B
  answered_with "B. Remove the dropped dependency" start-owner
}

# 7. An Owner gave no result

# Sets Issue 5 to an ended start of role $1, with the SHA $2 for a Verifier, that gave no result, and the fields of the JSON object $3.
no_result() {
  local sha=""
  [ -z "$2" ] || sha=" sha=$2"
  issue_5 "$(jq -n --arg body "Work.

<!-- oe:working role=$1 at=2027-01-15T07:20:00Z${sha} session=s1 start=${start_id} -->" --arg id "${start_id}" --argjson fields "$3" \
    '{$body, comments: [{by: "OWNER", at: "07:30", body: "<!-- oe:end -->\n<!-- start=\($id) -->"}]} + $fields')"
}

@test "the hold of an Owner with no result is stored with options A, B, and C" {
  no_result owner "" '{"branch": true}'
  hold_5

  [ "$(stored_question)" = "Decision: The agent implementing this Issue gave no result: who should continue the work?

Context:
- Goal: finish this Issue with a pull request an engineer merges.
- Stage: an agent was implementing or repairing the work.
- Why now: pr-owner started at 2027-01-15T07:20:00Z, ended at 2027-01-15T07:30:00Z, and gave no result

Options:
- A. Ask an Owner to try again
  - A new agent continues the work, with any guidance you give.
- B. Start over
  - Delete the Issue branch on GitHub, then confirm here; an agent starts the work again.
- C. Take over the Issue
  - You do the work on GitHub; nothing is recorded, and no agent starts." ]
}

@test "the hold of an Owner with no result and no Issue branch leaves option B out, and keeps the letter of C" {
  no_result owner "" '{"branch": false}'
  hold_5

  [ "$(stored_question | letters)" = AC ]
  try_reply B
  refused 2 "no option B"
}

@test "asking an Owner to try again records the option's meaning and the guidance" {
  no_result owner "" '{"branch": true}'
  hold_5

  reply a "Split the parser first"

  answered_with "A. Ask an Owner to try again" start-owner
  body_of_5 | grep -Fxq "    Split the parser first"
  body_of_5 | grep -Fxq -- "- Decision: The agent implementing this Issue gave no result: who should continue the work?"
}

@test "starting over after an Owner with no result is recorded only once the branch is gone" {
  no_result owner "" '{"branch": true}'
  hold_5

  try_reply B
  refused 4 "the Issue branch still exists"

  change_5 '.branch = false'
  [ "$(shown_question)" = "$(stored_question)" ]
  reply B
  answered_with "B. Start over" start-owner
}

@test "taking over an Issue writes no record" {
  no_result owner "" '{"branch": true}'
  hold_5

  try_reply C "I will fix it by hand"
  refused 7 "You do the work on GitHub"
}

@test "a reply in the person's own words that chooses no option is recorded as given" {
  no_result owner "" '{"branch": true}'
  hold_5

  reply "Try again, but only the parser"

  answered_with "Try again, but only the parser" start-owner
}

# 7. A Verifier gave no result

@test "the hold of a Verifier with no result is stored with options A, B, and C, and B asks for a re-run of the same head" {
  no_result verifier "${pr50}" '{"branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]}'
  hold_5

  [ "$(last_comment | sed -n 2p)" = "<!-- cause=verifier-no-result head=${pr50} -->" ]
  [ "$(stored_question)" = "Decision: The agent checking the pull request gave no result: how should verification finish?

Context:
- Goal: finish this Issue with a pull request an engineer merges.
- Stage: an agent was checking the pull request against the Issue.
- Why now: pr-verify started at 2027-01-15T07:20:00Z, ended at 2027-01-15T07:30:00Z, and gave no result

Options:
- A. Have an Owner investigate or change the work
  - An implementing agent looks into it, with any guidance you give.
- B. Judge the same revision again
  - A new agent checks the same commit; the code stays as it is.
- C. Take over the PR
  - You finish it on GitHub; nothing is recorded, and no agent starts." ]
  body_before="$(body_of_5)"
  reply B
  [ "$(last_comment | sed -n 1p)" = "<!-- oe:rerun -->" ]
  [ "$(body_of_5)" = "${body_before}" ]
  [ "$(ready_field 2)" = start-verifier ]
}

@test "a Verifier with no result leaves option B out when the head has a success that verified something and the PR is ready" {
  moved="$(printf '1%.0s' {1..40})"
  no_result verifier "${moved}" '{"branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "pushed": "07:12", "checks": {"test": "success"}, "verdicts": ["success"]}]}'
  hold_5

  [ "$(stored_question | letters)" = AC ]
}

@test "having an Owner investigate a Verifier with no result, and taking the PR over" {
  no_result verifier "${pr50}" '{"branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]}'
  hold_5

  try_reply C
  refused 7 "You finish it on GitHub"
  reply A
  answered_with "A. Have an Owner investigate or change the work" start-owner
}

# 8. The failed-check repair cap was reached

repair_cap() {
  issue_5 '{"branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "committed": "07:30", "checks": {"- D. Ship it": "failure"}, "commits": [
    {"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "failure"}},
    {"sha": "2222222222222222222222222222222222222222", "committed": "07:20", "checks": {"test": "failure"}}]}]}'
}

@test "the hold of the repair cap is stored with options A, B, and C, and a check's name never becomes an option" {
  repair_cap
  hold_5

  [ "$(stored_question)" = "Decision: Checks keep failing after repairs: who should repair the pull request, or should work start over?

Context:
- Goal: finish this Issue with a pull request an engineer merges.
- Stage: agents have already tried to repair the failed checks.
- Why now: 3 commits of PR #50 had a failed check since the latest answer; still: checks failed on bbbbbbb: - D. Ship it

Options:
- A. Authorize another repair
  - An agent repairs it again; failed commits are counted from this answer on.
- B. Start over
  - Delete the Issue branch on GitHub, then confirm here; an agent starts the work again.
- C. Take over the PR
  - You finish it on GitHub; nothing is recorded, and no agent starts." ]
  try_reply D
  refused 2 "no option D"
}

@test "each option of the repair cap: another repair, start over, and take over" {
  repair_cap
  hold_5

  try_reply C
  refused 7 "You finish it on GitHub"
  try_reply B
  refused 4 "the Issue branch still exists"
  reply A
  answered_with "A. Authorize another repair" start-owner
}

@test "starting over at the repair cap is recorded once the branch is gone" {
  repair_cap
  hold_5
  change_5 '.branch = false | .pull_requests[0].state = "closed"'

  reply B

  answered_with "B. Start over" start-owner
}

# 10. The head still has no checks

no_checks() {
  issue_5 '{"branch": true, "pull_requests": [{"number": 50, "opened": "07:10"}]}'
}

@test "the hold of missing checks is stored with options A, B, and C" {
  no_checks
  hold_5

  [ "$(stored_question)" = "Decision: No checks ran on the pull request: who should address the missing checks?

Context:
- Goal: finish this Issue with a pull request an engineer merges.
- Stage: the pull request is pushed and waits for its checks.
- Why now: no checks on bbbbbbb 3000s after its push

Options:
- A. Have an Owner investigate the missing checks
  - An implementing agent looks into it, with any guidance you give.
- B. Restore the checks on GitHub and have the same revision judged
  - Get checks to run on the same commit, then confirm here; an agent judges it.
- C. Take over the PR
  - You finish it on GitHub; nothing is recorded, and no agent starts." ]
}

@test "restored checks are judged only once they appear on the held revision" {
  no_checks
  hold_5

  try_reply B
  refused 4 "no checks have appeared"

  change_5 '.pull_requests[0].checks = {test: "success"}'
  reply B
  [ "$(last_comment | sed -n 1p)" = "<!-- oe:rerun -->" ]
  [ "$(ready_field 2)" = start-verifier ]
}

@test "having an Owner investigate missing checks, and taking the PR over" {
  no_checks
  hold_5

  try_reply C
  refused 7 "You finish it on GitHub"
  reply A
  answered_with "A. Have an Owner investigate the missing checks" start-owner
}

# 12. Verification failed

failed_verdict() {
  issue_5 '{"branch": true, "comments": [{"by": "OWNER", "at": "07:15", "body": "<!-- oe:rerun -->\nJudge it again"}],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["failure"]}]}'
}

@test "the hold of a failed verification is stored with options A, B, and C" {
  failed_verdict
  hold_5

  [ "$(stored_question)" = "Decision: Verification of the pull request failed: how should the failure be addressed?

Context:
- Goal: finish this Issue with a pull request an engineer merges.
- Stage: the checks are done, and an agent judged the pull request.
- Why now: failure verdict on bbbbbbb

Options:
- A. Have an Owner address the failed criteria
  - An implementing agent repairs the PR, with any guidance you give.
- B. Judge the same revision again
  - A new agent checks the same commit; the code stays as it is.
- C. Take over the PR
  - You finish it on GitHub; nothing is recorded, and no agent starts." ]
}

@test "judging a failed revision again carries the guidance as the re-run's decision" {
  failed_verdict
  hold_5

  reply B "The retry count is a default"

  [ "$(last_comment | sed -n 1p)" = "<!-- oe:rerun -->" ]
  body_of_5 | grep -Fxq -- "  - The retry count is a default"
  [ "$(ready_field 2)" = start-verifier ]
}

@test "judging the same revision again writes nothing once the PR's head moved, and the option is shown as gone" {
  failed_verdict
  hold_5
  change_5 '.pull_requests[0].head_sha = "4444444444444444444444444444444444444444"'

  [ "$(shown_question)" = "$(stored_question)
No longer available: B." ]
  try_reply B
  refused 4 "the PR's head is no longer the one this hold is about"
}

@test "judging the same revision again writes nothing once a success verified it and the PR is ready" {
  failed_verdict
  hold_5
  change_5 '.pull_requests[0].verdicts = [{state: "success", at: "07:50", description: "Verifier success on PR #50"}]'

  try_reply B
  refused 4 "has a success verdict that verified something"
}

@test "having an Owner address a failed verification, and taking the PR over" {
  failed_verdict
  hold_5

  try_reply C
  refused 7 "You finish it on GitHub"
  reply A
  answered_with "A. Have an Owner address the failed criteria" start-owner
}

# 12. Verification succeeded and the PR is still a draft

verified_draft() {
  issue_5 '{"branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "draft": true, "checks": {"test": "success"}, "verdicts": ["success"]}]}'
}

@test "the hold of a verified draft is stored with options A, B, and C" {
  verified_draft
  hold_5

  [ "$(stored_question)" = "Decision: Verification succeeded, but the pull request is still a draft: how should it proceed?

Context:
- Goal: finish this Issue with a pull request an engineer merges.
- Stage: the checks passed, and an agent judged the pull request.
- Why now: success verdict on bbbbbbb, but PR #50 is still a draft

Options:
- A. Have an Owner address remaining work
  - An implementing agent continues on the PR, with any guidance you give.
- B. Judge the same revision again
  - A new agent checks the same commit; the code stays as it is.
- C. Take over the draft
  - You can mark it ready and merge it by hand; nothing is recorded." ]
}

@test "each option of a verified draft: take over, and judge again" {
  verified_draft
  hold_5

  try_reply C
  refused 7 "You can mark it ready"
  reply B
  [ "$(last_comment | sed -n 1p)" = "<!-- oe:rerun -->" ]
}

@test "having an Owner address the remaining work of a verified draft" {
  verified_draft
  hold_5

  reply A

  answered_with "A. Have an Owner address remaining work" start-owner
}

# Which hold a reply is for

@test "a letter for a hold that a later one replaced writes nothing and names the open one" {
  no_result owner "" '{"branch": true}'
  hold_5
  command="$(ready_field 4)"
  change_5 '.comments += [{by: "OWNER", at: "08:00", body: "Go on"}]'
  bash "${oe}" hold o/r 5 --cause owner-no-result --options ABC "again" >/dev/null

  run --separate-stderr eval "${command%<reply>}A"

  [ "${status}" -eq 3 ]
  case "${stderr}" in *"https://github.com/o/r/issues/5#issuecomment-4"*) ;; *) false ;; esac
  [ "$(comment_count)" -eq 4 ]
}

@test "a letter for a hold that is no longer open writes nothing" {
  no_result owner "" '{"branch": true}'
  hold_5
  command="$(ready_field 4)"
  change_5 '.comments += [{by: "OWNER", at: "08:00", body: "Go on"}]'

  run --separate-stderr eval "${command%<reply>}A"

  [ "${status}" -eq 3 ]
  [ "$(comment_count)" -eq 3 ]
}

@test "a reply that names no hold is refused when the open hold holds a question" {
  no_result owner "" '{"branch": true}'
  hold_5
  comments_before=2 body_before="$(body_of_5)"

  run --separate-stderr bash "${oe}" question o/r 5 --answer A

  refused 3 "oe ready prints"
}

@test "guidance without an option's letter is refused" {
  no_result owner "" '{"branch": true}'
  hold_5

  try_reply "Try again" "and split it"
  refused 2 "letter"
}

@test "a reply writes nothing when the state of its option cannot be read" {
  closed_pr
  hold_5
  command="$(ready_field 4)"
  comments_before=1 body_before="$(body_of_5)"
  export GH_FAIL="num=5"

  run --separate-stderr eval "${command%<reply>}A"

  refused 1 "failed"
}

# The language

@test "in Japanese the question is Japanese with the same letters, and stays so for a reader whose language changed" {
  export GIT_CONFIG_VALUE_0=ja
  merged_pr
  hold_5

  [ "$(stored_question)" = "判断: PRはマージ済みですが、Issueが開いたままです。このマージでIssueは完了しましたか

背景:
- 目的: このIssueを、エンジニアがマージするPRで完了する
- 段階: マージした作業はベースブランチに入っている
- 今聞く理由: PR #50 merged; the Issue is still open

選択肢:
- A. 完了したIssueを閉じる
  - GitHubでIssueを閉じる。依存するIssueが始められる
- B. 残りの作業を続ける
  - IssueのブランチがマージしたPRのheadのままなら削除し、ここで知らせる" ]
  change_5 '.branch = false'
  export GIT_CONFIG_VALUE_0=en
  reply B
  last_comment | grep -Fxq "B. 残りの作業を続ける"
}

@test "every cause has the same letters in both languages" {
  for cause in pr-closed pr-merged dependency-dropped owner-no-result verifier-no-result repair-cap no-checks verify-failed verified-draft; do
    options=ABC fact=""
    [ "${cause}" != dependency-dropped ] || options=AB
    [ "${cause}" != pr-merged ] || options=AB fact="--merged-pr 50"
    for lang in en ja; do
      closed_pr
      # shellcheck disable=SC2086 # The fact is two arguments, or none.
      GIT_CONFIG_VALUE_0="${lang}" bash "${oe}" hold o/r 5 --cause "${cause}" --options "${options}" ${fact} "reason" >/dev/null
      [ "$(stored_question | letters)" = "${options}" ]
      [ "$(stored_question | grep -c '^  - .')" -eq "${#options}" ]
      [ "$(stored_question | grep -c null)" -eq 0 ]
    done
  done
}

@test "a hold with an unknown cause, an option its cause lacks, or a bad fact is refused and writes nothing" {
  closed_pr
  for args in "--cause nothing --options A" "--cause dependency-dropped --options ABC" "--cause pr-closed --options" "--cause pr-closed" \
    "--cause pr-merged --options AB" "--cause pr-closed --options AB --closed-pr x" "--cause pr-closed --options AB --merged-pr 50" "--merged-pr 50" "--options A"; do
    # shellcheck disable=SC2086 # Each word is one argument.
    run --separate-stderr bash "${oe}" hold o/r 5 ${args} "reason"
    [ "${status}" -eq 2 ]
  done
  [ "$(comment_count)" -eq 0 ]
}
