#!/usr/bin/env bats
# Tests for oe question --request, the change a person asks for in the session's conversation.
#
# - The tests run on the state that testdata/record-helpers.bash describes.
# - Where an entry goes in the Issue body is what testdata/question-rules.jq covers, and what oe ready makes of a request is what testdata/ready-decisions.jq covers.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  # shellcheck source=skills/orchestrate-epic/scripts/testdata/record-helpers.bash
  source "${BATS_TEST_DIRNAME}/testdata/record-helpers.bash"
  records_setup
  note="Decisions the engineer made on this Issue, and changes the engineer asked for. Each takes precedence over the criteria it contradicts, a later one over an earlier one, and each request is a criterion of its own."
}

# Requests the change $2 on Issue $1.
request() {
  run --separate-stderr bash "${BATS_TEST_DIRNAME}/oe-question.sh" o/r "$1" --request "$2" </dev/null
}

@test "a request is its own record, and its change is appended once to the decisions section" {
  github <<'JSON'
{"issues": [
  {"number": 5, "branch": true, "body": "## Verification\n\n- A test shows a full folder fails the export."},
  {"number": 6, "branch": true, "body": "```\n- Request: Add CSV export\n```"}
]}
JSON

  OPENCODE_SESSION_ID=ses-1 request 5 "Rename the flag to --force"
  [ "${status}" -eq 0 ]
  [ "${output}" = $'request\thttps://github.com/o/r/issues/5#issuecomment-1' ]
  [ "$(comment_count 5)" -eq 1 ]
  [ "$(last_comment 5 | sed -n 1,3p)" = "<!-- oe:request -->
<!-- session=ses-1 harness=opencode -->
### Request, recorded by the orchestrate-epic session" ]
  holds "$(last_comment 5)" $'\nRename the flag to --force\n'
  expected="## Verification

- A test shows a full folder fails the export.

## Decisions

${note}

- Request: Rename the flag to --force"
  [ "$(issue_body 5)" = "${expected}" ]

  request 5 "Rename the flag to --force"
  [ "${status}" -eq 0 ]
  [ "$(issue_body 5)" = "${expected}" ]

  # The same text outside the section is no entry.
  request 6 "Add CSV export"
  [ "${status}" -eq 0 ]
  [ "$(issue_body 6 | sed -n '/^## Decisions$/,$p' | grep -c '^- Request: Add CSV export$')" -eq 1 ]
}

@test "in Japanese the decisions section has a Japanese heading, note, and label" {
  reader ja
  github <<<'{"issues": [{"number": 5, "branch": true, "body": "## 背景\n\n書き出しが黙って失敗する。"}]}'

  request 5 "フラグ名を --force に変える"

  [ "${status}" -eq 0 ]
  [ "$(issue_body 5)" = "## 背景

書き出しが黙って失敗する。

## 決定事項

このIssueの質問にエンジニアが出した決定と、エンジニアが頼んだ変更です。各決定は矛盾する基準より優先し、後の決定は先の決定より優先します。各依頼はそれ自体が基準です。

- 依頼: フラグ名を --force に変える" ]
}

@test "a failed decision write leaves no record, and a rerun after a failed record write adds no second decision" {
  github <<<'{"issues": [{"number": 5, "branch": true, "body": "Work."}]}'

  GH_FAIL="-X PATCH" request 5 "Rename the flag to --force"
  [ "${status}" -eq 1 ]
  [ "$(comment_count 5)" -eq 0 ]
  [ "$(issue_body 5)" = "Work." ]

  GH_FAIL="-X POST" request 5 "Rename the flag to --force"
  [ "${status}" -eq 1 ]
  [ "$(comment_count 5)" -eq 0 ]

  request 5 "Rename the flag to --force"
  [ "${status}" -eq 0 ]
  [ "$(comment_count 5)" -eq 1 ]
  [ "$(issue_body 5 | grep -c '^- Request: ')" -eq 1 ]
}

@test "an empty request and a nonnumeric OE_NOW are refused before writing" {
  github <<<'{"issues": [{"number": 5, "branch": true, "body": "Work."}]}'
  cp "${OE_GITHUB}" before.json

  request 5 "  "
  [ "${status}" -eq 2 ]

  OE_NOW='1 + 1' request 5 "Rename the flag"
  [ "${status}" -eq 2 ]
  [ "${stderr_lines[0]}" = 'OE_NOW must be epoch seconds' ]

  cmp before.json "${OE_GITHUB}"
}

# Requests a change on each Issue that stdin names with the exit code it gives, and checks that a refused one changes nothing on GitHub.
requests_exit() {
  while read -r n code; do
    cp "${OE_GITHUB}" before.json
    request "${n}" "Rename the flag"
    echo "Issue ${n}: exit ${status}, ${stderr}"
    [ "${status}" -eq "${code}" ]
    [ "${code}" -eq 0 ] || cmp before.json "${OE_GITHUB}"
  done
}

@test "oe question refuses a request where oe ready waits on the person or on an agent, and accepts it where oe ready goes on" {
  # testdata/ready-decisions.jq gives these Issues wait-answer, wait-agent, start-verifier, wait-merge, and wait-agent.
  github <"${BATS_TEST_DIRNAME}/testdata/request-issues.json"

  requests_exit <<<$'5 5\n6 6\n7 0\n8 0\n9 6'
}

@test "a request is refused on a question, and on a marker whose agent has no result and did not end 2 minutes ago" {
  github <<'JSON'
{"issues": [
  {"number": 5, "branch": true, "comments": [{"by": "OWNER", "at": "07:30", "body": "<!-- oe:question -->\nDecision: x"}]},
  {"number": 6, "branch": true, "body": "<!-- oe:working role=owner at=2027-01-15T07:20:00Z session=s1 start=0123456789abcdef0123456789abcdef -->",
    "comments": [{"by": "OWNER", "at": "07:40", "body": "<!-- oe:end -->\n<!-- start=0123456789abcdef0123456789abcdef -->"}]},
  {"number": 7, "branch": true, "body": "<!-- oe:working role=owner at=2027-01-15T07:20:00Z session=s1 start=0123456789abcdef0123456789abcdef -->",
    "comments": [{"by": "OWNER", "at": "07:59", "body": "<!-- oe:end -->\n<!-- start=0123456789abcdef0123456789abcdef -->"}]},
  {"number": 8, "branch": true, "body": "<!-- oe:working role=owner at=2027-01-15T07:30:00Z session=s1 -->",
    "pull_requests": [{"number": 80, "opened": "07:10", "committed": "07:20", "no_activity": true, "checks": {"test": "success"}}]},
  {"number": 9, "branch": true, "body": "<!-- oe:working role=verifier at=2027-01-15T07:50:00Z sha=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb90 session=s1 -->",
    "pull_requests": [{"number": 90, "opened": "07:10", "checks": {"test": "success"}}]},
  {"number": 10, "branch": true, "body": "<!-- oe:working role=owner at=2027-01-15T01:50:00Z session=s1 -->"},
  {"number": 11, "branch": true, "body": "<!-- oe:working role=owner at=2027-01-15T07:00:00Z session=s1 -->",
    "pull_requests": [{"number": 110, "opened": "07:10", "checks": {"test": "success"}}]},
  {"number": 12, "branch": true, "body": "<!-- oe:working role=owner at=2027-01-15T07:20:00Z session=s1 -->", "comments": [
    {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
    {"by": "OWNER", "at": "07:40", "body": "<!-- oe:answer -->\nTry again"}]}
]}
JSON

  # The marker of Issue 10 expired, the one of Issue 11 has its result in a push, and an answer ended the one of Issue 12.
  # In Issue 8 the head has no push in the repository activity, so its commit time, before the marker's start, counts.
  requests_exit <<<$'5 5\n6 0\n7 6\n8 6\n9 6\n10 0\n11 0\n12 0'

  request 8 "Rename the flag"
  holds "${stderr}" "the working marker of Issue #8 is live"
}
