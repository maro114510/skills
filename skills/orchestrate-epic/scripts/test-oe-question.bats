#!/usr/bin/env bats
# Tests for oe question writing an Owner's question, and the re-run request the person gives in the session's conversation.
#
# - testdata/question-rules.jq holds the cases that a question's text, an Issue body, or a head's statuses alone decide, and one jq start decides them all.
# - The other tests run oe question whole on the state that testdata/record-helpers.bash describes.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  # shellcheck source=skills/orchestrate-epic/scripts/testdata/record-helpers.bash
  source "${BATS_TEST_DIRNAME}/testdata/record-helpers.bash"
  records_setup
}

# Asks the question in testdata/question-$1.txt, or on stdin when $1 is -, on Issue $2.
ask() {
  local text="${BATS_TEST_DIRNAME}/testdata/question-$1.txt"
  [ "$1" != - ] || text=/dev/stdin
  run --separate-stderr bash "${BATS_TEST_DIRNAME}/oe-question.sh" o/r "$2" <"${text}"
}

# Requests a re-run on Issue $1, with the decision $2 when given.
rerun() {
  run --separate-stderr bash "${BATS_TEST_DIRNAME}/oe-question.sh" o/r "$1" --rerun "${@:2}"
}

# Prints the jq program that decides the cases of testdata/question-rules.jq with the rules as they are.
# shellcheck disable=SC2016,SC2154 # The $ names in the printf formats are jq's, and oe-config.sh sets verify_context.
rules_program() {
  # shellcheck source=skills/orchestrate-epic/scripts/oe-config.sh
  source "${BATS_TEST_DIRNAME}/oe-config.sh"
  local question facts
  question="$(<"${BATS_TEST_DIRNAME}/oe-question.jq")"
  facts="$(cat "${BATS_TEST_DIRNAME}"/{oe-records,oe-marker,oe-facts}.jq)"
  filter_of() { printf '%s' "${*: -1}"; }
  printf 'def problems_in($lang): def lang: $lang;\n%s\nproblems;\n' "${question}"
  printf 'def body_with($lang; $heading; $note; $entry): def lang: $lang;\n%s\n' "${question}"
  printf 'add_decision($heading; $note; $entry | if has("request") then request_entry("Request"; .request) else decision_entry(.decision; .answer; .url) end);\n'
  printf 'def verdict_lines: %s;\n' "$(verify_statuses filter_of o/r sha)"
  printf 'def verdict_after($rerun_at): def oe_bot: "";\n%s\n%s\n' "$(marker_jq_prelude "${OE_NOW}")" "${facts}"
  printf '[verdict_lines | split("\\t") | {state: .[0], at: .[1], verified: (.[2] == "true")}] | latest_verdict($rerun_at)\n'
  printf '| if . == null then "none" elif .verified then "verified" else .state end;\n'
  cat "${BATS_TEST_DIRNAME}/testdata/question-rules.jq"
}

@test "the rules give every case of question-rules.jq its result" {
  rules_program >rules.jq

  run jq -nr --rawfile en "${BATS_TEST_DIRNAME}/testdata/question-en.txt" --rawfile ja "${BATS_TEST_DIRNAME}/testdata/question-ja.txt" -f rules.jq

  echo "${output}"
  [ "${status}" -eq 0 ]
  [[ "${output}" =~ ^[1-9][0-9]*\ cases,\ 0\ differ$ ]]
}

@test "a question is written with its text, after the start ID of the working marker it was written under, and with no session's ID" {
  github <<'JSON'
{"issues": [
  {"number": 5, "branch": true,
    "body": "Work.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z session=s1 drafted=2027-01-15T07:00:00Z start=0123456789abcdef0123456789abcdef -->"},
  {"number": 6, "branch": true, "body": "<!-- oe:working role=owner at=2027-01-15T07:00:00Z session=s1 -->"},
  {"number": 7, "branch": true, "body": "Work."}
]}
JSON

  CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=agent-1 ask en 5
  [ "${status}" -eq 0 ]
  [ "${output}" = $'question\thttps://github.com/o/r/issues/5#issuecomment-1' ]
  [ "$(comment_count 5)" -eq 1 ]
  body="$(last_comment 5)"
  [ "$(sed -n 1,3p <<<"${body}")" = "<!-- oe:question -->
<!-- start=0123456789abcdef0123456789abcdef -->
### Question from the orchestrate-epic agent working on this Issue" ]
  holds "${body}" $'\n- A. Email the team on failure\n'
  holds "${body}" $'\n- B. Leave it as is\n'

  # A marker with no start ID, and no marker, leave the line out.
  ask en 6
  [ "$(last_comment 6 | sed -n 2p)" = "### Question from the orchestrate-epic agent working on this Issue" ]

  reader ja
  ask ja 7
  [ "${status}" -eq 0 ]
  holds "$(last_comment 7)" $'\n- A. 失敗時にチームへメールする\n'
  [ "$(last_comment 7 | sed -n 2p)" = "### このIssueを担当するorchestrate-epicのエージェントからの質問" ]
}

@test "a question whose Issue body cannot be read is still written, and a failed write exits 1" {
  github <<<'{"issues": [{"number": 5, "branch": true, "body": "<!-- oe:working role=owner at=2027-01-15T07:00:00Z start=0123456789abcdef0123456789abcdef -->"}]}'

  GH_FAIL='repos/o/r/issues/5 --jq' ask en 5
  [ "${status}" -eq 0 ]
  [ "$(comment_count 5)" -eq 1 ]
  [ "$(last_comment 5 | sed -n 2p)" = "### Question from the orchestrate-epic agent working on this Issue" ]

  GH_FAIL=issues/5/comments ask en 5
  [ "${status}" -eq 1 ]
  [ "$(comment_count 5)" -eq 1 ]
}

@test "a question that breaks the template, or is empty, is refused with the reason and writes nothing" {
  github <<<'{"issues": [{"number": 5, "branch": true}]}'

  ask - 5 < <(sed 's/^- B\. /- /' "${BATS_TEST_DIRNAME}/testdata/question-en.txt")
  [ "${status}" -eq 2 ]
  holds "${stderr}" 'option 2 must start with "- B. "'

  ask - 5 </dev/null
  [ "${status}" -eq 2 ]
  [ "$(comment_count 5)" -eq 0 ]
}

hold='{"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"}'

@test "a re-run request is its own record that names the hold, with its decision in the body when it has one" {
  github <<JSON
{"issues": [
  {"number": 5, "branch": true, "body": "The export retries once.", "comments": [${hold}],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["failure"]}]},
  {"number": 6, "branch": true, "body": "The export retries once.",
    "comments": [{"by": "OWNER", "at": "07:30", "body": "<!-- oe:question -->\n### Question\n\nDecision: Does the retry count bind?\n\n---\nAnswer here."}],
    "pull_requests": [{"number": 60, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["failure"]}]}
]}
JSON

  DSH_SESSION_ID=ses-1 rerun 5
  [ "${status}" -eq 0 ]
  [ "${output}" = $'rerun\thttps://github.com/o/r/issues/5#issuecomment-1' ]
  [ "$(comment_count 5)" -eq 2 ]
  [ "$(last_comment 5 | sed -n 1,3p)" = "<!-- oe:rerun -->
<!-- session=ses-1 harness=dsh -->
### Re-run request, recorded by the orchestrate-epic session" ]
  holds "$(last_comment 5)" "https://github.com/o/r/issues/5#issuecomment-1"
  [ "$(issue_body 5)" = "The export retries once." ]

  rerun 6 "It is a default"
  [ "${status}" -eq 0 ]
  holds "$(last_comment 6)" $'\nIt is a default\n'
  [ "$(issue_body 6)" = "The export retries once.

## Decisions

Decisions the engineer made on this Issue's questions. Each takes precedence over the criteria it contradicts, and a later one over an earlier one.

- Decision: Does the retry count bind?
  - It is a default
  - https://github.com/o/r/issues/6#issuecomment-1" ]
}

@test "a re-run request on a head that a success verified is accepted only while its PR is a draft" {
  verified='{"state": "success", "at": "07:45", "description": "Verifier success on PR #50"}'
  github <<JSON
{"issues": [
  {"number": 5, "branch": true, "comments": [${hold}], "pull_requests": [{"number": 50, "opened": "07:10", "verdicts": [${verified}, "failure"]}]},
  {"number": 6, "branch": true, "comments": [${hold}], "pull_requests": [{"number": 60, "opened": "07:10", "draft": true, "verdicts": [${verified}]}]},
  {"number": 7, "branch": true, "comments": [${hold}], "pull_requests": [{"number": 70, "opened": "07:10",
    "verdicts": [{"state": "success", "at": "07:45", "description": "Verifier success on PR #70, but nothing was verified"}]}]}
]}
JSON

  rerun 5
  [ "${status}" -eq 4 ]
  [ "$(comment_count 5)" -eq 1 ]

  rerun 6
  [ "${status}" -eq 0 ]
  [ "$(last_comment 6 | sed -n 1p)" = "<!-- oe:rerun -->" ]

  # A success that verified nothing refuses nothing, even on a PR ready for review.
  rerun 7
  [ "${status}" -eq 0 ]
  [ "$(comment_count 7)" -eq 2 ]

  # A draft state that cannot be read decides nothing.
  GH_FAIL=repos/o/r/pulls/50 rerun 5
  [ "${status}" -eq 1 ]
  [ "$(comment_count 5)" -eq 1 ]
}

@test "a re-run request with nothing to judge again, or with an empty decision, is refused and writes nothing" {
  github <<JSON
{"issues": [
  {"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "verdicts": ["failure"]}]},
  {"number": 6, "branch": true, "comments": [${hold}, {"by": "OWNER", "at": "07:40", "body": "<!-- oe:answer -->\nRetry with a smaller batch"}],
    "pull_requests": [{"number": 60, "opened": "07:10", "verdicts": ["failure"]}]},
  {"number": 7, "branch": true, "comments": [${hold}, {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}],
    "pull_requests": [{"number": 70, "opened": "07:10", "verdicts": ["failure"]}]},
  {"number": 8, "branch": true, "comments": [${hold}]},
  {"number": 9, "comments": [{"by": "OWNER", "at": "07:50", "body": "<!-- oe:hold -->\n<!-- pr=90 -->\nPR #90 merged; the Issue is still open"}],
    "pull_requests": [{"number": 90, "state": "merged", "opened": "07:10", "merged": "07:40"}]}
]}
JSON
  cp "${OE_GITHUB}" before.json

  # 5 has no hold, 6 an answered one, 7 one that a request already ended, 8 no PR, and 9 only a merged one.
  while read -u 4 -r n code; do
    rerun "${n}"
    echo "Issue ${n}: exit ${status}, ${stderr}"
    [ "${status}" -eq "${code}" ]
  done 4<<<$'5 3\n6 3\n7 3\n8 4\n9 4'
  rerun 8 "  "
  [ "${status}" -eq 2 ]

  cmp before.json "${OE_GITHUB}"
}

@test "a re-run is accepted when the head's only verdict is older than the latest re-run request" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "comments": [
    {"by": "OWNER", "at": "07:25", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
    {"by": "OWNER", "at": "07:30", "body": "<!-- oe:rerun -->\nJudge it again"},
    {"by": "OWNER", "at": "07:40", "body": "<!-- oe:hold -->\npr-verify started at 07:31 and gave no result"}],
  "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"},
    "verdicts": [{"state": "success", "at": "07:20", "description": "Verifier success on PR #50"}]}]}]}
JSON

  rerun 5

  [ "${status}" -eq 0 ]
  [ "$(comment_count 5)" -eq 4 ]
}
