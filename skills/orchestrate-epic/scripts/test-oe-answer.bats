#!/usr/bin/env bats
# Tests for oe question --answer, and for how oe ready and pr-owner read the records that oe question and oe hold write.
#
# - The tests run on the state that testdata/record-helpers.bash describes.
# - Where a decision goes in the Issue body is what testdata/question-rules.jq covers, and which records oe ready trusts is what testdata/ready-decisions.jq covers.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  # shellcheck source=skills/orchestrate-epic/scripts/testdata/record-helpers.bash
  source "${BATS_TEST_DIRNAME}/testdata/record-helpers.bash"
  records_setup
  # An Issue number and the English question that follows skills/shared/question.md, as oe question wrote it on that Issue.
  asked="$(jq -Rsc '{by: "OWNER", at: "07:10", body: ("<!-- oe:question -->\n### Question from the orchestrate-epic agent working on this Issue\n\n" + . + "\n---\nAnswer here.")}' \
    "${BATS_TEST_DIRNAME}/testdata/question-en.txt")"
}

# Answers $2 on Issue $1.
answer() {
  run --separate-stderr bash "${BATS_TEST_DIRNAME}/oe-question.sh" o/r "$1" --answer "$2"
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

@test "questions, holds, and the person's answers to them pass from one command to the next" {
  github <<'JSON'
{"issues": [
  {"number": 5, "branch": true, "body": "Work.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z start=0123456789abcdef0123456789abcdef -->"},
  {"number": 6, "branch": true},
  {"number": 7, "pull_requests": [{"number": 70, "state": "merged", "opened": "07:10", "merged": "07:40"}]},
  {"number": 8, "pull_requests": [{"number": 80, "state": "merged", "opened": "07:10", "merged": "07:40"}]}
]}
JSON
  # A record file that an older oe left on this host stops nothing.
  key="$(printf o/r | git hash-object --stdin)"
  mkdir -p "${OE_STATE_DIR}/records/${key}"
  echo 'not json' >"${OE_STATE_DIR}/records/${key}/5.jsonl"

  bash "${oe}" question o/r 5 <"${BATS_TEST_DIRNAME}/testdata/question-en.txt"
  bash "${oe}" hold o/r 6 "PR #60 was closed without merging"
  bash "${oe}" hold o/r 7 "PR #70 merged; the Issue is still open" pr-merged
  bash "${oe}" hold o/r 8 "PR #80 merged; the Issue is still open" pr-merged
  bash "${oe}" question o/r 8 <"${BATS_TEST_DIRNAME}/testdata/question-en.txt"

  # A letter gives the option it names.
  DSH_SESSION_ID=ses-1 answer 5 b
  [ "${status}" -eq 0 ]
  [ "${output%%$'\t'*}" = answer ]
  [ "$(comment_count 5)" -eq 2 ]
  [ "$(last_comment 5 | sed -n 1,3p)" = "<!-- oe:answer -->
<!-- session=ses-1 harness=dsh -->
### Answer to the question, recorded by the orchestrate-epic session" ]
  holds "$(last_comment 5)" $'\nB. Leave it as is\n'
  holds "$(last_comment 5)" "https://github.com/o/r/issues/5#issuecomment-1"

  # Any other text is written as given, here to a hold.
  answer 6 "Reopen the PR, and keep files for 30 days"
  [ "${status}" -eq 0 ]
  holds "$(last_comment 6)" $'\nReopen the PR, and keep files for 30 days\n'
  holds "$(last_comment 6)" "https://github.com/o/r/issues/6#issuecomment-1"
  answer 7 "Continue the remaining work"
  [ "${status}" -eq 0 ]
  answer 8 A
  [ "${status}" -eq 0 ]

  # The answer to the hold of a merge releases the merged PR, and the answer to a question that came after that hold does not.
  run --separate-stderr bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(printf '%s\n' "${lines[@]}" | cut -f1,2)" = $'5\tstart-owner\n6\tstart-owner\n7\tstart-owner\n8\thold' ]
  [ "$(cut -f3 <<<"${lines[2]}")" = "no PR yet" ]
  [ "$(cut -f3 <<<"${lines[3]}")" = "PR #80 merged; the Issue is still open" ]

  # An Owner reads the question and the answer without their hidden lines.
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

@test "pr-owner's Answers read trusts the holds that oe ready trusts" {
  # testdata/ready-decisions.jq gives a hold by each of these authors its action, with the bot example.
  jq -n '{issues: [{number: 5, branch: true, comments: [
    (["OWNER", "MEMBER", "COLLABORATOR", "CONTRIBUTOR", "NONE"][] | {by: ., login: "", type: "User", name: .}),
    (["example", "Bot"], ["example", "User"], ["other", "Bot"] | {by: "NONE", login: .[0], type: .[1], name: join(" ")})
    | . + {at: "07:30", body: "<!-- oe:hold -->\n\(.name)"}]}]}' | github
  filter="$(owner_answers_filter)"

  run env OE_BOT=example gh api repos/o/r/issues/5/comments --paginate --jq "${filter}"
  [ "$(jq -r '.body | split("\n")[1]' <<<"${output}" | tr '\n' ,)" = "OWNER,MEMBER,COLLABORATOR,example Bot," ]

  run env OE_BOT= gh api repos/o/r/issues/5/comments --paginate --jq "${filter}"
  [ "$(jq -r '.body | split("\n")[1]' <<<"${output}" | tr '\n' ,)" = "OWNER,MEMBER,COLLABORATOR," ]
}

@test "the person's answer in a clone that opts in writes the decision and comment with the person's token" {
  git init -q
  git config skills.bot 'example[bot]'
  github <<<"{\"issues\": [{\"number\": 5, \"branch\": true, \"comments\": [${asked}]}]}"

  # The version log of a clone asks apm for the install record, which testdata/path fakes too.
  run --separate-stderr env GH_TOKEN=person-token GH_EXPECT_WRITE_TOKEN=person-token bash "${oe}" question o/r 5 --answer A

  [ "${status}" -eq 0 ]
  [ "$(comment_count 5)" -eq 2 ]
  holds "$(last_comment 5)" $'\nA. Email the team on failure\n'
  holds "$(issue_body 5)" $'\n  - A. Email the team on failure\n'
}

@test "an answer that names no option, an empty one, and one to an Issue without a question are refused and write nothing" {
  github <<<"{\"issues\": [{\"number\": 5, \"branch\": true, \"comments\": [${asked}]}, {\"number\": 6, \"branch\": true}]}"
  cp "${OE_GITHUB}" before.json

  answer 5 C
  [ "${status}" -eq 2 ]
  answer 5 "  "
  [ "${status}" -eq 2 ]
  answer 6 A
  [ "${status}" -eq 3 ]

  cmp before.json "${OE_GITHUB}"
}

@test "a failed decision write leaves no answer, and a rerun after a failed answer write adds no second decision" {
  github <<<"{\"issues\": [{\"number\": 5, \"branch\": true, \"body\": \"Exports fail silently.\", \"comments\": [${asked}]}]}"
  decided="Exports fail silently.

## Decisions

Decisions the engineer made on this Issue's questions. Each takes precedence over the criteria it contradicts, and a later one over an earlier one.

- Decision: The nightly export fails on a full folder: how should it respond?
  - B. Leave it as is
  - https://github.com/o/r/issues/5#issuecomment-1"

  GH_FAIL="-X PATCH" answer 5 B
  [ "${status}" -eq 1 ]
  [ "$(comment_count 5)" -eq 1 ]
  [ "$(issue_body 5)" = "Exports fail silently." ]

  GH_FAIL="-X POST" answer 5 B
  [ "${status}" -eq 1 ]
  [ "$(comment_count 5)" -eq 1 ]
  [ "$(issue_body 5)" = "${decided}" ]

  answer 5 B
  [ "${status}" -eq 0 ]
  [ "$(comment_count 5)" -eq 2 ]
  [ "$(issue_body 5)" = "${decided}" ]
}

@test "in Japanese the decisions section has a Japanese heading and note" {
  reader ja
  jq -n --rawfile question "${BATS_TEST_DIRNAME}/testdata/question-ja.txt" '{issues: [{number: 5, branch: true, body: "## 背景\n\n書き出しが黙って失敗する。",
    comments: [{by: "OWNER", at: "07:10", body: "<!-- oe:question -->\n### 質問\n\n\($question)"}]}]}' | github

  answer 5 A

  [ "${status}" -eq 0 ]
  [ "$(issue_body 5)" = "## 背景

書き出しが黙って失敗する。

## 決定事項

このIssueの質問にエンジニアが出した決定です。各決定は矛盾する基準より優先し、後の決定は先の決定より優先します。

- 判断: 夜間の書き出しが満杯のフォルダで失敗したとき、どう対応するか
  - A. 失敗時にチームへメールする
  - https://github.com/o/r/issues/5#issuecomment-1" ]
}
