#!/usr/bin/env bats
# Tests for oe question recording the person's answer, given in the session's conversation, on the Issue and its decision in the Issue body.
#
# - Each test writes the GitHub state it needs as JSON, then runs oe against it.
# - testdata/fake-gh.sh stands in for gh, answers every read from that state, and applies every write to it.
# - git config skills.lang sets the reader's language, through the environment, so the user's config never leaks in.
# - Every comment oe writes is by the OWNER at 08:00, and every test runs at 08:00.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

load testdata/version-helpers

setup() {
  bats_require_minimum_version 1.5.0
  # oe ready keeps its cache here, so the cache never outlives a test.
  export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache"
  export OE_STATE_DIR="${BATS_TEST_TMPDIR}/state"
  oe="${BATS_TEST_DIRNAME}/oe"
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  printf '#!/usr/bin/env bash\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' "${BATS_TEST_DIRNAME}" >"${BATS_TEST_TMPDIR}/bin/gh"
  chmod +x "${BATS_TEST_TMPDIR}/bin/gh"
  # Some tests run in a clone, where the version log asks for the install record and the harness version.
  fake_version_commands "${BATS_TEST_TMPDIR}/bin"
  export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
  export OE_GITHUB="${BATS_TEST_TMPDIR}/github.json"
  # 2027-01-15 08:00 UTC
  export OE_NOW=1800000000
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  cd "${BATS_TEST_TMPDIR}" || return 1
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=skills.lang GIT_CONFIG_VALUE_0=en
  # The harness running the tests sets its own session variables, which each test that needs one sets itself.
  unset OE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID OPENCODE_SESSION_ID CLAUDECODE
  printf '%s\n' '{"default_branch": {"checks": {"test": "success"}}, "issues": [{"number": 5, "branch": true}]}' >"${OE_GITHUB}"
}

# Writes an Owner's question with options A and B on Issue 5 through oe question.
ask() {
  bash "${oe}" question o/r 5 >/dev/null <<'EOF'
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

# Prints how many comments Issue 5 has in the saved GitHub state.
comment_count() {
  jq '.issues[0].comments // [] | length' "${OE_GITHUB}"
}

# Prints the body of the newest comment on Issue 5 in the saved GitHub state.
last_comment() {
  jq -r '.issues[0].comments | last | .body' "${OE_GITHUB}"
}

# Prints the action that oe ready gives Issue 5.
action_of_5() {
  bash "${oe}" ready o/r 1 | while IFS=$'\t' read -r n action _; do
    if [ "${n}" = 5 ]; then
      echo "${action}"
    fi
  done
}

@test "an answer by an option's letter is written on the Issue, and oe ready reads it as the engineer's answer" {
  ask
  [ "$(action_of_5)" = wait-answer ]

  run bash "${oe}" question o/r 5 --answer b

  [ "${status}" -eq 0 ]
  [ "${output%%$'\t'*}" = answer ]
  [ "$(comment_count)" -eq 2 ]
  body="$(last_comment)"
  [ "${body%%$'\n'*}" = "<!-- oe:answer -->" ]
  [ "${body}" != "${body#*$'\n'B. Leave it as is$'\n'}" ]
  [ "${body}" != "${body#*https://github.com/o/r/issues/5#issuecomment-1}" ]
  [ "$(action_of_5)" = start-owner ]
}

@test "an answer carries the ID and the harness of the session that wrote it on a hidden line after its marker" {
  ask

  DSH_SESSION_ID=ses-1 run bash "${oe}" question o/r 5 --answer b

  [ "${status}" -eq 0 ]
  [ "$(last_comment | sed -n 1,3p)" = "<!-- oe:answer -->
<!-- session=ses-1 harness=dsh -->
### Answer to the question, recorded by the orchestrate-epic session" ]
  [ "$(action_of_5)" = start-owner ]
}

@test "the question oe ready shows for an Owner's question written under a working marker leaves out the start ID's hidden line" {
  jq '.issues[0].body = "Work.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z start=0123456789abcdef0123456789abcdef -->"' \
    "${OE_GITHUB}" >"${OE_GITHUB}.new" && mv "${OE_GITHUB}.new" "${OE_GITHUB}"
  ask

  run bash "${oe}" ready o/r 1

  IFS=$'\t' read -r n action reason _ <<<"${lines[0]}"
  [ "${n} ${action}" = "5 wait-answer" ]
  [ "${reason%%\\n- Goal*}" = 'question https://github.com/o/r/issues/5#issuecomment-1 has no answer yet:\nDecision: The nightly export fails on a full folder: how should it respond?\n\nContext:' ]
}

# Prints the jq filter of pr-owner's Answers read, with <trusted> replaced by the condition its SKILL.md pastes there.
owner_answers_filter() {
  local skill="${BATS_TEST_DIRNAME}/../../pr-owner/SKILL.md" trusted filter
  trusted="$(awk '/pasted verbatim:/ {found = 1; next} found && /```text/ {inside = 1; next} inside && /```/ {exit} inside' "${skill}" | sed 's/^ *//')"
  filter="$(sed -n "s/^ *- Answers: .*--jq '\([^']*\)'.*/\1/p" "${skill}")"
  [ -n "${trusted}" ] && [ -n "${filter}" ] || return 1
  # Split around the one placeholder, because a pattern replacement takes the backslashes out of the condition.
  printf '%s%s%s' "${filter%%<trusted>*}" "${trusted}" "${filter#*<trusted>}"
}

@test "the question and the answer an Owner reads through pr-owner's Answers read hold no hidden line" {
  jq '.issues[0].body = "Work.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z start=0123456789abcdef0123456789abcdef -->"' \
    "${OE_GITHUB}" >"${OE_GITHUB}.new" && mv "${OE_GITHUB}.new" "${OE_GITHUB}"
  ask
  DSH_SESSION_ID=ses-1 bash "${oe}" question o/r 5 --answer b >/dev/null
  [ "$(jq -r '.issues[0].comments[] | .body | split("\n")[1]' "${OE_GITHUB}")" = "<!-- start=0123456789abcdef0123456789abcdef -->
<!-- session=ses-1 harness=dsh -->" ]
  filter="$(owner_answers_filter)"

  run env OE_BOT= gh api repos/o/r/issues/5/comments --paginate --jq "${filter}"

  [ "${status}" -eq 0 ]
  [ "$(jq -rs 'map(.body | split("\n")[0:2] | join("\n")) | join("\n")' <<<"${output}")" = "<!-- oe:question -->
### Question from the orchestrate-epic agent working on this Issue
<!-- oe:answer -->
### Answer to the question, recorded by the orchestrate-epic session" ]
}

# Sets Issue 5 to a branch with no PR and one hold by an author with the association $1, and, when $2 and $3 are given, the login $2 and the account type $3.
hold_by() {
  jq -n --arg by "$1" --arg login "${2:-}" --arg type "${3:-}" \
    '{default_branch: {checks: {test: "success"}}, issues: [{number: 5, branch: true, comments: [
      {by: $by, at: "07:30", body: "<!-- oe:hold -->\nPR #50 was closed without merging"}
        + (if $login == "" then {} else {login: $login, type: $type} end)]}]}' >"${OE_GITHUB}"
}

# Prints how many comments on Issue 5 pr-owner's Answers read keeps, with OE_BOT taken from git config as its SKILL.md takes it.
# Prints nothing when the read cannot be taken from SKILL.md, so a count of none never passes by default.
owner_kept() {
  local filter
  filter="$(owner_answers_filter)" || return 1
  OE_BOT="$(git config --get skills.bot)" gh api repos/o/r/issues/5/comments --paginate --jq "${filter}" | jq -s length
}

@test "a hold by an OWNER is trusted by both oe ready and pr-owner's Answers read" {
  hold_by OWNER

  [ "$(action_of_5)" = wait-answer ]
  [ "$(owner_kept)" -eq 1 ]
}

@test "a hold by a MEMBER is trusted by both oe ready and pr-owner's Answers read" {
  hold_by MEMBER

  [ "$(action_of_5)" = wait-answer ]
  [ "$(owner_kept)" -eq 1 ]
}

@test "a hold by a COLLABORATOR is trusted by both oe ready and pr-owner's Answers read" {
  hold_by COLLABORATOR

  [ "$(action_of_5)" = wait-answer ]
  [ "$(owner_kept)" -eq 1 ]
}

@test "a hold by a CONTRIBUTOR is trusted by neither oe ready nor pr-owner's Answers read" {
  hold_by CONTRIBUTOR

  [ "$(action_of_5)" = start-owner ]
  [ "$(owner_kept)" -eq 0 ]
}

@test "a hold by an author with no association is trusted by neither oe ready nor pr-owner's Answers read" {
  hold_by NONE

  [ "$(action_of_5)" = start-owner ]
  [ "$(owner_kept)" -eq 0 ]
}

@test "a hold by the agents' bot is trusted by both oe ready and pr-owner's Answers read" {
  git config --global skills.bot example
  hold_by NONE example Bot

  [ "$(action_of_5)" = wait-answer ]
  [ "$(owner_kept)" -eq 1 ]
}

@test "a hold by a user whose login is the agents' bot's is trusted by neither oe ready nor pr-owner's Answers read" {
  git config --global skills.bot example
  hold_by NONE example User

  [ "$(action_of_5)" = start-owner ]
  [ "$(owner_kept)" -eq 0 ]
}

@test "a hold by a bot other than the agents' bot stops oe ready, and pr-owner's Answers read does not count it" {
  git config --global skills.bot example
  hold_by NONE other Bot

  run --separate-stderr bash "${oe}" ready o/r 1
  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  [ "${stderr}" != "${stderr#*Bot other}" ]
  [ "$(owner_kept)" -eq 0 ]
}

@test "the person's answer in a clone that opts in writes the decision and comment with the person's token" {
  git init -q
  git config skills.bot 'example[bot]'
  ask

  run env GH_TOKEN=person-token GH_EXPECT_WRITE_TOKEN=person-token bash "${oe}" question o/r 5 --answer A

  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 2 ]
  last_comment | grep -Fxq 'A. Email the team on failure'
  body_of_5 | grep -Fq 'A. Email the team on failure'
}

@test "an answer to a hold is written on the Issue against the hold, and oe ready then starts an Owner" {
  bash "${oe}" hold o/r 5 "PR #50 was closed without merging" >/dev/null
  [ "$(action_of_5)" = wait-answer ]

  run --separate-stderr bash "${oe}" question o/r 5 --answer "Reopen the PR and continue"

  [ "${status}" -eq 0 ]
  [ "${output%%$'\t'*}" = answer ]
  [ "$(comment_count)" -eq 2 ]
  body="$(last_comment)"
  [ "${body%%$'\n'*}" = "<!-- oe:answer -->" ]
  [ "${body}" != "${body#*https://github.com/o/r/issues/5#issuecomment-1}" ]
  [ "${body}" != "${body#*$'\n'Reopen the PR and continue$'\n'}" ]
  [ "$(action_of_5)" = start-owner ]
}

@test "a free-text answer is written as given, and oe ready reads it as the engineer's answer" {
  ask

  run bash "${oe}" question o/r 5 --answer "Email the team, and keep files for 30 days"

  [ "${status}" -eq 0 ]
  body="$(last_comment)"
  [ "${body%%$'\n'*}" = "<!-- oe:answer -->" ]
  [ "${body}" != "${body#*$'\n'Email the team, and keep files for 30 days$'\n'}" ]
  [ "$(action_of_5)" = start-owner ]
}

@test "a letter that no option has is refused and writes nothing" {
  ask

  run bash "${oe}" question o/r 5 --answer C

  [ "${status}" -eq 2 ]
  [ "$(comment_count)" -eq 1 ]
}

@test "an empty answer is refused and writes nothing" {
  ask

  run bash "${oe}" question o/r 5 --answer "  "

  [ "${status}" -eq 2 ]
  [ "$(comment_count)" -eq 1 ]
}

@test "an Issue without a question gets no answer" {
  run bash "${oe}" question o/r 5 --answer A

  [ "${status}" -eq 3 ]
  [ "$(comment_count)" -eq 0 ]
}

# Sets the body of Issue 5 in the saved GitHub state to $1.
issue_body() {
  jq --arg body "$1" '.issues[0].body = $body' "${OE_GITHUB}" >"${OE_GITHUB}.new" && mv "${OE_GITHUB}.new" "${OE_GITHUB}"
}

# Prints the body of Issue 5 in the saved GitHub state.
body_of_5() {
  jq -r '.issues[0].body // ""' "${OE_GITHUB}"
}

criteria_body='## Background

Exports fail silently.

## Acceptance Criteria

- The export retries once.'

decisions_note="Decisions the engineer made on this Issue's questions. Each takes precedence over the criteria it contradicts, and a later one over an earlier one."

@test "an answer by an option's letter appends the decision line and the chosen option to a decisions section, leaving the rest of the body as it was" {
  issue_body "${criteria_body}"
  ask

  run bash "${oe}" question o/r 5 --answer b

  [ "${status}" -eq 0 ]
  [ "$(body_of_5)" = "${criteria_body}

## Decisions

${decisions_note}

- Decision: The nightly export fails on a full folder: how should it respond?
  - B. Leave it as is
  - https://github.com/o/r/issues/5#issuecomment-1" ]
}

@test "a second answer appends its decision after the first and keeps the first" {
  issue_body "${criteria_body}"
  ask
  bash "${oe}" question o/r 5 --answer A >/dev/null
  ask

  run bash "${oe}" question o/r 5 --answer "Email the team, and keep files for 30 days"

  [ "${status}" -eq 0 ]
  [ "$(body_of_5)" = "${criteria_body}

## Decisions

${decisions_note}

- Decision: The nightly export fails on a full folder: how should it respond?
  - A. Email the team on failure
  - https://github.com/o/r/issues/5#issuecomment-1
- Decision: The nightly export fails on a full folder: how should it respond?
  - Email the team, and keep files for 30 days
  - https://github.com/o/r/issues/5#issuecomment-3" ]
}

@test "a decisions section followed by another section gets the new decision at its own end" {
  issue_body "## Decisions

${decisions_note}

- Decision: Which folder?
  - A. The shared one
  - https://github.com/o/r/issues/5#issuecomment-9

## Notes

Keep this."
  ask

  run bash "${oe}" question o/r 5 --answer B

  [ "${status}" -eq 0 ]
  [ "$(body_of_5)" = "## Decisions

${decisions_note}

- Decision: Which folder?
  - A. The shared one
  - https://github.com/o/r/issues/5#issuecomment-9
- Decision: The nightly export fails on a full folder: how should it respond?
  - B. Leave it as is
  - https://github.com/o/r/issues/5#issuecomment-1

## Notes

Keep this." ]
}

@test "a multi-line free-text answer stays inside its decision" {
  issue_body "${criteria_body}"
  ask

  run bash "${oe}" question o/r 5 --answer "Email the team.
Keep files for 30 days."

  [ "${status}" -eq 0 ]
  [ "$(body_of_5)" = "${criteria_body}

## Decisions

${decisions_note}

- Decision: The nightly export fails on a full folder: how should it respond?
  - Email the team.
    Keep files for 30 days.
  - https://github.com/o/r/issues/5#issuecomment-1" ]
}

@test "in Japanese the decisions section has a Japanese heading and note" {
  export GIT_CONFIG_VALUE_0=ja
  issue_body "## 背景

書き出しが黙って失敗する。"
  bash "${oe}" question o/r 5 >/dev/null <<'EOF'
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

  run bash "${oe}" question o/r 5 --answer A

  [ "${status}" -eq 0 ]
  [ "$(body_of_5)" = "## 背景

書き出しが黙って失敗する。

## 決定事項

このIssueの質問にエンジニアが出した決定です。各決定は矛盾する基準より優先し、後の決定は先の決定より優先します。

- 判断: 夜間の書き出しが満杯のフォルダで失敗したとき、どう対応するか
  - A. 失敗時にチームへメールする
  - https://github.com/o/r/issues/5#issuecomment-1" ]
}

@test "when writing the answer fails after the decision, a rerun records the answer without a second decision" {
  issue_body "${criteria_body}"
  ask
  expected="${criteria_body}

## Decisions

${decisions_note}

- Decision: The nightly export fails on a full folder: how should it respond?
  - B. Leave it as is
  - https://github.com/o/r/issues/5#issuecomment-1"

  GH_FAIL="-X POST" run bash "${oe}" question o/r 5 --answer B

  [ "${status}" -eq 1 ]
  [ "$(comment_count)" -eq 1 ]
  [ "$(body_of_5)" = "${expected}" ]

  run bash "${oe}" question o/r 5 --answer B

  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 2 ]
  [ "$(body_of_5)" = "${expected}" ]
}

@test "when writing the decision fails, no answer is written" {
  issue_body "${criteria_body}"
  ask

  GH_FAIL="-X PATCH" run bash "${oe}" question o/r 5 --answer B

  [ "${status}" -eq 1 ]
  [ "$(comment_count)" -eq 1 ]
  [ "$(body_of_5)" = "${criteria_body}" ]
}

@test "a record file an older oe left on this host does not stop an answer" {
  ask
  key="$(printf o/r | git hash-object --stdin)"
  mkdir -p "${OE_STATE_DIR}/records/${key}"
  echo 'not json' >"${OE_STATE_DIR}/records/${key}/5.jsonl"

  run --separate-stderr bash "${oe}" question o/r 5 --answer A

  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 2 ]
}

@test "a merged PR whose branch GitHub deleted is held until the person answers the hold written for that merge, then an Owner starts over" {
  printf '%s\n' '{"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}]}]}' >"${OE_GITHUB}"

  run bash "${oe}" ready o/r 1
  IFS=$'\t' read -r _ action _ command _ <<<"${lines[0]}"
  [ "${action}" = hold ]
  eval "${command}" >/dev/null
  [ "$(action_of_5)" = wait-answer ]

  run --separate-stderr bash "${oe}" question o/r 5 --answer "Continue the remaining work"
  [ "${status}" -eq 0 ]

  run bash "${oe}" ready o/r 1
  IFS=$'\t' read -r _ action reason _ <<<"${lines[0]}"
  [ "${action} ${reason}" = "start-owner no PR yet" ]
}

@test "a merged PR is held again when the person answers an Owner's question that came after the hold of the merge" {
  printf '%s\n' '{"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}]}]}' >"${OE_GITHUB}"
  bash "${oe}" ready o/r 1 | while IFS=$'\t' read -r _ _ _ command _; do eval "${command}" >/dev/null; done
  ask
  run --separate-stderr bash "${oe}" question o/r 5 --answer A
  [ "${status}" -eq 0 ]

  run bash "${oe}" ready o/r 1
  IFS=$'\t' read -r _ action reason _ <<<"${lines[0]}"

  [ "${action} ${reason}" = "hold PR #50 merged; the Issue is still open" ]
}
