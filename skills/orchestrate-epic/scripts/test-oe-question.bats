#!/usr/bin/env bats
# Tests for oe question writing an Owner's question, and the re-run request the person gives in the session's conversation.
#
# - Each test writes the GitHub state it needs as JSON, then runs oe question against it.
# - testdata/fake-gh.sh stands in for gh, answers every read from that state, and applies every write to it.
# - git config skills.lang sets the reader's language, through the environment, so the user's config never leaks in.
# - Every comment oe writes is by the OWNER at 08:00.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  bats_require_minimum_version 1.5.0
  oe="${BATS_TEST_DIRNAME}/oe"
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  printf '#!/usr/bin/env bash\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' "${BATS_TEST_DIRNAME}" >"${BATS_TEST_TMPDIR}/bin/gh"
  chmod +x "${BATS_TEST_TMPDIR}/bin/gh"
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  cd "${BATS_TEST_TMPDIR}" || return 1
  export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
  export OE_GITHUB="${BATS_TEST_TMPDIR}/github.json"
  printf '%s\n' '{"issues": [{"number": 5, "branch": true}]}' >"${OE_GITHUB}"
  reader en
  # The harness running the tests sets its own session variables, which each test that needs one sets itself.
  unset OE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID OPENCODE_SESSION_ID CLAUDECODE
}

# Sets the reader's language to $1 through git config skills.lang.
reader() {
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=skills.lang GIT_CONFIG_VALUE_0="$1"
}

# Prints how many comments Issue 5 has in the saved GitHub state.
comment_count() {
  jq '.issues[0].comments // [] | length' "${OE_GITHUB}"
}

# Prints the body of the newest comment on Issue 5 in the saved GitHub state.
last_comment() {
  jq -r '.issues[0].comments | last | .body' "${OE_GITHUB}"
}

# Prints a question in the template's structure, in English, with a letter on each option.
english_question() {
  cat <<'EOF'
Decision: The nightly export fails on a full folder: how should it respond?

Context:
- Goal: the sales team reads yesterday's orders each morning.
- Stage: the export runs nightly but has no error handling.
- Why now: last night the folder filled up, and nobody was told.

Criteria:
- Failures are noticed quickly.

Options:
- A. Email the team on failure
  - Noticed within minutes; deletes nothing.
- B. Leave it as is
  - No work; failures found the next morning.

Recommendation: A, email the team; it meets the criterion.

Agreement: Shall I email the team on failure? If not, which option?
EOF
}

# Prints the same question in Japanese.
japanese_question() {
  cat <<'EOF'
判断: 夜間の書き出しが満杯のフォルダで失敗したとき、どう対応するか

背景:
- 目的: 営業チームが毎朝前日の注文を読む
- 段階: 書き出しは毎晩動くが、失敗時の処理がない
- 今聞く理由: 昨夜フォルダが満杯になり、誰も気づかなかった

基準:
- 失敗にすぐ気づける

選択肢:
- A. 失敗時にチームへメールする
  - 数分で気づき、何も消さない
- B. 今のままにする
  - 作業なし、翌朝まで気づかない

推奨: A。基準を満たすため

合意: 失敗時にメールしてよいですか。違う場合はどの選択肢にしますか
EOF
}

@test "a question in the template's structure is written with a letter on each option" {
  run bash "${oe}" question o/r 5 < <(english_question)

  [ "${status}" -eq 0 ]
  [ "${output}" = $'question\thttps://github.com/o/r/issues/5#issuecomment-1' ]
  [ "$(comment_count)" -eq 1 ]
  body="$(last_comment)"
  [ "${body%%$'\n'*}" = "<!-- oe:question -->" ]
  [ "${body}" != "${body#*$'\n- A. Email the team on failure\n'}" ]
  [ "${body}" != "${body#*$'\n- B. Leave it as is\n'}" ]
}

@test "a question in Japanese is written for a Japanese reader" {
  reader ja

  run bash "${oe}" question o/r 5 < <(japanese_question)

  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 1 ]
  body="$(last_comment)"
  [ "${body}" != "${body#*$'\n- A. 失敗時にチームへメールする\n'}" ]
}

@test "a question missing a template part is refused and writes nothing" {
  run bash "${oe}" question o/r 5 < <(english_question | sed '/^Criteria:/,/^$/d')

  [ "${status}" -eq 2 ]
  [ "$(comment_count)" -eq 0 ]
}

@test "a question holding two decisions is refused and writes nothing" {
  run bash "${oe}" question o/r 5 < <(english_question && echo && english_question)

  [ "${status}" -eq 2 ]
  [ "${output}" != "${output#*one decision}" ]
  [ "$(comment_count)" -eq 0 ]
}

@test "an option without its letter is refused and writes nothing" {
  run bash "${oe}" question o/r 5 < <(english_question | sed 's/^- B\. /- /')

  [ "${status}" -eq 2 ]
  [ "$(comment_count)" -eq 0 ]
}

@test "options lettered out of order are refused and write nothing" {
  run bash "${oe}" question o/r 5 < <(english_question | sed 's/^- B\. /- C. /')

  [ "${status}" -eq 2 ]
  [ "$(comment_count)" -eq 0 ]
}

@test "an option without the line on how it fares is refused and writes nothing" {
  run bash "${oe}" question o/r 5 < <(english_question | sed '/Noticed within minutes/d')

  [ "${status}" -eq 2 ]
  [ "$(comment_count)" -eq 0 ]
}

@test "a question in another language than the reader's is refused and writes nothing" {
  run bash "${oe}" question o/r 5 < <(japanese_question)

  [ "${status}" -eq 2 ]
  [ "$(comment_count)" -eq 0 ]

  reader ja
  run bash "${oe}" question o/r 5 < <(english_question)

  [ "${status}" -eq 2 ]
  [ "$(comment_count)" -eq 0 ]
}

@test "an empty question is refused and writes nothing" {
  run bash "${oe}" question o/r 5 </dev/null

  [ "${status}" -eq 2 ]
  [ "$(comment_count)" -eq 0 ]
}

# Sets the body of Issue 5 in the saved GitHub state to $1.
issue_body() {
  jq --arg body "$1" '.issues[0].body = $body' "${OE_GITHUB}" >"${OE_GITHUB}.new" && mv "${OE_GITHUB}.new" "${OE_GITHUB}"
}

@test "an Owner's question carries the start ID of the working marker it was written under on a hidden line after its marker, and no session's ID" {
  issue_body $'Work.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z session=s1 start=0123456789abcdef0123456789abcdef -->'

  CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=agent-1 run bash "${oe}" question o/r 5 < <(english_question)

  [ "${status}" -eq 0 ]
  [ "$(last_comment | sed -n 1,3p)" = "<!-- oe:question -->
<!-- start=0123456789abcdef0123456789abcdef -->
### Question from the orchestrate-epic agent working on this Issue" ]
}

@test "an Owner's question under a working marker with the time oe converted the PR to a draft carries its start ID" {
  issue_body $'Work.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z session=s1 drafted=2027-01-15T07:00:00Z start=0123456789abcdef0123456789abcdef -->'

  CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=agent-1 run bash "${oe}" question o/r 5 < <(english_question)

  [ "${status}" -eq 0 ]
  [ "$(last_comment | sed -n 2p)" = "<!-- start=0123456789abcdef0123456789abcdef -->" ]
}

@test "an Owner's question under a working marker with no start ID, or under none, carries no hidden line" {
  issue_body '<!-- oe:working role=owner at=2027-01-15T07:00:00Z session=s1 -->'
  run bash "${oe}" question o/r 5 < <(english_question)
  [ "${status}" -eq 0 ]
  [ "$(last_comment | sed -n 2p)" = "### Question from the orchestrate-epic agent working on this Issue" ]

  issue_body 'Work.'
  run bash "${oe}" question o/r 5 < <(english_question)
  [ "${status}" -eq 0 ]
  [ "$(last_comment | sed -n 2p)" = "### Question from the orchestrate-epic agent working on this Issue" ]
}

@test "an Owner's question whose Issue body cannot be read is still written, with no hidden line" {
  issue_body $'Work.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z session=s1 start=0123456789abcdef0123456789abcdef -->'
  export GH_FAIL='repos/o/r/issues/5 --jq'

  run --separate-stderr bash "${oe}" question o/r 5 < <(english_question)

  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 1 ]
  [ "$(last_comment | sed -n 2p)" = "### Question from the orchestrate-epic agent working on this Issue" ]
}

@test "a failed GitHub write exits 1" {
  export GH_FAIL=issues/5/comments

  run bash "${oe}" question o/r 5 < <(english_question)

  [ "${status}" -eq 1 ]
}

# Sets the saved GitHub state to Issue 5 with the body $1, the comments in the JSON array $2, and PR 50 whose head has the verify statuses in the JSON array $3.
# A verify status is a state written at 07:20, or {state, at}.
issue_with_pr() {
  jq -n --arg body "$1" --argjson comments "$2" --argjson verdicts "$3" \
    '{issues: [{number: 5, branch: true, body: $body, comments: $comments,
      pull_requests: [{number: 50, opened: "07:10", checks: {test: "success"}, verdicts: $verdicts}]}]}' >"${OE_GITHUB}"
}

hold_on_failure='[{"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"}]'

# Prints the body of Issue 5 in the saved GitHub state.
body_of_5() {
  jq -r '.issues[0].body // ""' "${OE_GITHUB}"
}

@test "while the Issue waits on the person and the head has a failure verdict, a re-run request is written as its own record, not an answer" {
  issue_with_pr "" "${hold_on_failure}" '["failure"]'

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 0 ]
  [ "${output}" = $'rerun\thttps://github.com/o/r/issues/5#issuecomment-1' ]
  [ "$(comment_count)" -eq 2 ]
  body="$(last_comment)"
  [ "${body%%$'\n'*}" = "<!-- oe:rerun -->" ]
  [ "${body}" != "${body#*https://github.com/o/r/issues/5#issuecomment-1}" ]
}

@test "a re-run request carries the ID and the harness of the session that wrote it on a hidden line after its marker" {
  issue_with_pr "" "${hold_on_failure}" '["failure"]'

  DSH_SESSION_ID=ses-1 run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 0 ]
  [ "$(last_comment | sed -n 1,3p)" = "<!-- oe:rerun -->
<!-- session=ses-1 harness=dsh -->
### Re-run request, recorded by the orchestrate-epic session" ]
}

# Prints the action that oe ready gives Issue 5 at 08:00, the time of every comment oe writes, with its cache kept in this test.
action_of_5() {
  OE_NOW=1800000000 XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache" OE_STATE_DIR="${BATS_TEST_TMPDIR}/state" \
    bash "${oe}" ready o/r 1 | while IFS=$'\t' read -r n action _; do
    if [ "${n}" = 5 ]; then
      echo "${action}"
    fi
  done
}

@test "after a trusted plain comment on a hold, a re-run request that oe question writes ends the wait in oe ready, so the failed head gets a Verifier again" {
  issue_with_pr "" "${hold_on_failure%]}, {\"by\": \"OWNER\", \"at\": \"07:40\", \"body\": \"Not yet\"}]" '["failure"]'
  [ "$(action_of_5)" = wait-answer ]

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 0 ]
  [ "$(action_of_5)" = start-verifier ]
}

@test "a re-run request is refused and writes nothing when the hold is already answered" {
  issue_with_pr "" '[
    {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
    {"by": "OWNER", "at": "07:40", "body": "<!-- oe:answer -->\nRetry with a smaller batch"}
  ]' '["failure"]'

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 3 ]
  [ "$(comment_count)" -eq 2 ]
}

@test "a re-run request is refused and writes nothing when the Issue has no hold or question" {
  issue_with_pr "" '[]' '["failure"]'

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 3 ]
  [ "$(comment_count)" -eq 0 ]
}

@test "a second re-run request for the same hold is refused, because the first already ended the wait" {
  issue_with_pr "" '[
    {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
    {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
  ]' '["failure"]'

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 3 ]
  [ "$(comment_count)" -eq 2 ]
}

verified_success='{"state": "success", "at": "07:45", "description": "Verifier success on PR #50"}'
unverified_success='{"state": "success", "at": "07:45", "description": "Verifier success on PR #50, but nothing was verified"}'

# Sets PR 50 of the saved GitHub state to a draft.
draft_pr() {
  jq '.issues[0].pull_requests[0].draft = true' "${OE_GITHUB}" >"${OE_GITHUB}.new" && mv "${OE_GITHUB}.new" "${OE_GITHUB}"
}

@test "a re-run request is refused and writes nothing when the head has a success verdict that verified something and the PR is ready for review" {
  issue_with_pr "" "${hold_on_failure}" "[${verified_success}, \"failure\"]"

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 4 ]
  [ "$(comment_count)" -eq 1 ]
}

@test "a re-run request is refused when the success verdict verified something and left a criterion unconfirmed" {
  issue_with_pr "" "${hold_on_failure}" '[{"state": "success", "at": "07:45", "description": "Verifier success on PR #50, but 1 criterion is unconfirmed"}]'

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 4 ]
  [ "$(comment_count)" -eq 1 ]
}

@test "a re-run request is accepted when the head has a success verdict that verified something and the PR is a draft" {
  issue_with_pr "" "${hold_on_failure}" "[${verified_success}]"
  draft_pr

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 2 ]
  [ "$(last_comment | sed -n 1p)" = "<!-- oe:rerun -->" ]
}

@test "a re-run request is accepted when the head has a success verdict that verified nothing, even when the PR is ready for review" {
  issue_with_pr "" "${hold_on_failure}" "[${unverified_success}]"

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 2 ]
}

@test "a re-run request is accepted after oe verdict wrote a success that verified nothing, so question reads the caveat verdict writes" {
  issue_with_pr "" "${hold_on_failure}" '[]'
  head_of_pr_50=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb50

  run bash "${oe}" verdict o/r 5 "${head_of_pr_50}" success <<<"criterion 1 -> manual: needs a person to look at the screen"
  [ "${status}" -eq 0 ]
  [ "${output}" = $'verdict\tsuccess\t'"${head_of_pr_50}" ]

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 2 ]
  [ "$(last_comment | sed -n 1p)" = "<!-- oe:rerun -->" ]
}

@test "a re-run request is accepted when the head has no verdict" {
  issue_with_pr "" "${hold_on_failure}" '[]'

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 2 ]
}

@test "a re-run request is accepted when the head has no verdict but a pending one" {
  issue_with_pr "" "${hold_on_failure}" '["pending"]'

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 2 ]
}

@test "a re-run request is accepted when the head's only verdict is older than the latest re-run request" {
  issue_with_pr "" '[
    {"by": "OWNER", "at": "07:25", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
    {"by": "OWNER", "at": "07:30", "body": "<!-- oe:rerun -->\nJudge it again"},
    {"by": "OWNER", "at": "07:40", "body": "<!-- oe:hold -->\npr-verify started at 07:31 and gave no result"}
  ]' '[{"state": "success", "at": "07:20", "description": "Verifier success on PR #50"}]'

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 4 ]
}

@test "a re-run request fails and writes nothing when the PR's draft state cannot be read" {
  issue_with_pr "" "${hold_on_failure}" "[${verified_success}]"
  export GH_FAIL='repos/o/r/pulls/50'

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 1 ]
  [ "$(comment_count)" -eq 1 ]
}

@test "a re-run request is accepted when the head's failure verdict is newer than the latest re-run request" {
  issue_with_pr "" '[
    {"by": "OWNER", "at": "07:25", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
    {"by": "OWNER", "at": "07:30", "body": "<!-- oe:rerun -->\nJudge it again"},
    {"by": "OWNER", "at": "07:50", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"}
  ]' '[{"state": "failure", "at": "07:45"}, {"state": "failure", "at": "07:20"}]'

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 4 ]
}

@test "a re-run request is refused and writes nothing when the Issue has no open PR" {
  printf '%s\n' '{"issues": [{"number": 5, "branch": true, "comments": [{"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nno PR"}]}]}' >"${OE_GITHUB}"

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 4 ]
  [ "$(comment_count)" -eq 1 ]
}

@test "a re-run request is refused and writes nothing while the Issue's PR is merged" {
  printf '%s\n' '{"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}], "comments": [{"by": "OWNER", "at": "07:50", "body": "<!-- oe:hold -->\n<!-- pr=50 -->\nPR #50 merged; the Issue is still open"}]}]}' >"${OE_GITHUB}"

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 4 ]
  [ "$(comment_count)" -eq 1 ]
}

criteria_body='## Background

Exports fail silently.

## Acceptance Criteria

- The export retries once.'

@test "a re-run request with a decision appends it to the decisions section, leaving the rest of the body as it was" {
  issue_with_pr "${criteria_body}" "${hold_on_failure}" '["failure"]'

  run bash "${oe}" question o/r 5 --rerun "The retry count is a default, not a requirement"

  [ "${status}" -eq 0 ]
  [ "$(body_of_5)" = "${criteria_body}

## Decisions

Decisions the engineer made on this Issue's questions. Each takes precedence over the criteria it contradicts, and a later one over an earlier one.

- https://github.com/o/r/issues/5#issuecomment-1
  - The retry count is a default, not a requirement" ]
  body="$(last_comment)"
  [ "${body}" != "${body#*$'\n'The retry count is a default, not a requirement$'\n'}" ]
}

@test "a re-run request without a decision leaves the Issue body unchanged" {
  issue_with_pr "${criteria_body}" "${hold_on_failure}" '["failure"]'

  run bash "${oe}" question o/r 5 --rerun

  [ "${status}" -eq 0 ]
  [ "$(body_of_5)" = "${criteria_body}" ]
}

@test "a re-run request with an empty decision is refused and writes nothing" {
  issue_with_pr "${criteria_body}" "${hold_on_failure}" '["failure"]'

  run bash "${oe}" question o/r 5 --rerun "  "

  [ "${status}" -eq 2 ]
  [ "$(comment_count)" -eq 1 ]
  [ "$(body_of_5)" = "${criteria_body}" ]
}

@test "a re-run request with a decision on a question files the decision under the question's Decision line" {
  issue_with_pr "${criteria_body}" '[{"by": "OWNER", "at": "07:30", "body": "<!-- oe:question -->\n### Question\n\nDecision: Does the retry count bind?\n\n---\nAnswer here."}]' '["failure"]'

  run bash "${oe}" question o/r 5 --rerun "It is a default"

  [ "${status}" -eq 0 ]
  [ "$(body_of_5)" = "${criteria_body}

## Decisions

Decisions the engineer made on this Issue's questions. Each takes precedence over the criteria it contradicts, and a later one over an earlier one.

- Decision: Does the retry count bind?
  - It is a default
  - https://github.com/o/r/issues/5#issuecomment-1" ]
}
