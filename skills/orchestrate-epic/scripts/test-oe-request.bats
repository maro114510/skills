#!/usr/bin/env bats
# Tests for oe question recording a change the person asks for in the session's conversation, and for oe ready reading it.
#
# - Each test writes the GitHub state it needs as JSON, then runs oe against it.
# - testdata/fake-gh.sh stands in for gh, answers every read from that state, and applies every write to it.
# - git config skills.lang sets the reader's language, through the environment, so the user's config never leaks in.
# - Every comment oe writes is by the OWNER at 08:00, and every test runs at 08:00.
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
  cd "${BATS_TEST_TMPDIR}" || return 1
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=skills.lang GIT_CONFIG_VALUE_0=en
  # The harness running the tests sets its own session variables, which each test that needs one sets itself.
  unset OE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID OPENCODE_SESSION_ID CLAUDECODE
  # The head SHA fake-github.jq gives PR 50.
  pr50="$(printf 'b%.0s' {1..38})50"
  # The start ID of every marker that ended.
  start_id=0123456789abcdef0123456789abcdef
  criteria_body="## Requirements

- The export reports a failure.

## Verification

- A test shows a full folder fails the export."
  note="Decisions the engineer made on this Issue, and changes the engineer asked for. Each takes precedence over the criteria it contradicts, a later one over an earlier one, and each request is a criterion of its own."
}

# Sets the saved GitHub state to Issue 5 with the body $1, the comments in the JSON array $2, and, when $3 is given, PR 50 with the verdicts in the JSON array $3.
issue() {
  jq -n --arg body "$1" --argjson comments "${2:-[]}" --argjson verdicts "${3:-null}" \
    '{issues: [{number: 5, branch: true, body: $body, comments: $comments}
      + (if $verdicts == null then {} else {pull_requests: [{number: 50, opened: "07:10", checks: {test: "success"}, verdicts: $verdicts}]} end)]}' \
    >"${OE_GITHUB}"
}

# Prints a working marker line of role $1 started at $2, HH:MM, with the SHA $3 for a Verifier, and a start ID when $4 is given, because only an agent that ended has an end record to find by it.
marker() {
  local sha="" start=""
  [ -z "${3:-}" ] || sha=" sha=$3"
  [ -z "${4:-}" ] || start=" start=${start_id}"
  printf '<!-- oe:working role=%s at=2027-01-15T%s:00Z%s session=s1%s -->' "$1" "$2" "${sha}" "${start}"
}

# Prints, as a JSON array, the end record that oe end wrote for start_id, which GitHub timestamped at $1, HH:MM.
end_records() {
  jq -nc --arg id "${start_id}" --arg at "$1" '[{by: "OWNER", at: $at, body: "<!-- oe:end -->\n<!-- start=\($id) -->"}]'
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

# Prints the action that oe ready gives Issue 5.
action_of_5() {
  bash "${oe}" ready o/r 1 | while IFS=$'\t' read -r n action _; do
    if [ "${n}" = 5 ]; then
      echo "${action}"
    fi
  done
}

hold_comment='{"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"}'

# Recording

@test "a request with a nonnumeric OE_NOW is rejected before writing" {
  issue "${criteria_body}"

  OE_NOW='1 + 1' run --separate-stderr bash "${oe}" question o/r 5 --request "Rename the flag to --force"

  [ "${status}" -eq 2 ]
  [ "${stderr_lines[0]}" = 'OE_NOW must be epoch seconds' ]
  [ "$(comment_count)" -eq 0 ]
  [ "$(body_of_5)" = "${criteria_body}" ]
}

@test "a request is written as its own record, and its change is appended to a new decisions section" {
  issue "${criteria_body}" '[]'

  run bash "${oe}" question o/r 5 --request "Rename the flag to --force"

  [ "${status}" -eq 0 ]
  [ "${output}" = $'request\thttps://github.com/o/r/issues/5#issuecomment-1' ]
  [ "$(comment_count)" -eq 1 ]
  body="$(last_comment)"
  [ "${body%%$'\n'*}" = "<!-- oe:request -->" ]
  [ "${body}" != "${body#*$'\nRename the flag to --force\n'}" ]
  [ "$(body_of_5)" = "${criteria_body}

## Decisions

${note}

- Request: Rename the flag to --force" ]
}

@test "a request carries the ID and the harness of the session that wrote it on a hidden line after its marker" {
  issue "${criteria_body}" '[]'

  OPENCODE_SESSION_ID=ses-1 run bash "${oe}" question o/r 5 --request "Rename the flag to --force"

  [ "${status}" -eq 0 ]
  [ "$(last_comment | sed -n 1,3p)" = "<!-- oe:request -->
<!-- session=ses-1 harness=opencode -->
### Request, recorded by the orchestrate-epic session" ]
}

@test "a request is appended to an existing decisions section after the decisions in it" {
  issue "${criteria_body}

## Decisions

${note}

- Decision: Keep the folder?
  - A. Keep it
  - https://github.com/o/r/issues/5#issuecomment-1" '[]'

  run bash "${oe}" question o/r 5 --request "Also log the folder path"

  [ "${status}" -eq 0 ]
  [ "$(body_of_5)" = "${criteria_body}

## Decisions

${note}

- Decision: Keep the folder?
  - A. Keep it
  - https://github.com/o/r/issues/5#issuecomment-1
- Request: Also log the folder path" ]
}

@test "a multi-line request stays inside its entry" {
  issue "${criteria_body}" '[]'

  run bash "${oe}" question o/r 5 --request $'Rename the flag\n\nKeep the old name as an alias'

  [ "${status}" -eq 0 ]
  [ "$(body_of_5)" = "${criteria_body}

## Decisions

${note}

- Request: Rename the flag

  Keep the old name as an alias" ]
}

@test "the same request given twice is appended to the decisions section exactly once" {
  issue "${criteria_body}" '[]'

  run bash "${oe}" question o/r 5 --request "Rename the flag to --force"
  [ "${status}" -eq 0 ]
  run bash "${oe}" question o/r 5 --request "Rename the flag to --force"
  [ "${status}" -eq 0 ]

  [ "$(body_of_5 | grep -c '^- Request: Rename the flag to --force$')" -eq 1 ]
}

@test "an identical entry outside the decisions section does not stop the request from being appended to it" {
  issue "${criteria_body}

\`\`\`
- Request: Add CSV export
\`\`\`" '[]'

  run bash "${oe}" question o/r 5 --request "Add CSV export"

  [ "${status}" -eq 0 ]
  [ "$(body_of_5 | sed -n '/^## Decisions$/,$p' | grep -c '^- Request: Add CSV export$')" -eq 1 ]
}

@test "when writing the record fails after the decision, a rerun records the request without a second decision" {
  issue "${criteria_body}" '[]'

  GH_FAIL="-X POST" run bash "${oe}" question o/r 5 --request "Rename the flag to --force"
  [ "${status}" -eq 1 ]
  [ "$(comment_count)" -eq 0 ]

  run bash "${oe}" question o/r 5 --request "Rename the flag to --force"
  [ "${status}" -eq 0 ]
  [ "$(comment_count)" -eq 1 ]
  [ "$(body_of_5 | grep -c '^- Request: ')" -eq 1 ]
}

@test "when writing the decision fails, no request is written" {
  issue "${criteria_body}" '[]'

  GH_FAIL="-X PATCH" run bash "${oe}" question o/r 5 --request "Rename the flag to --force"

  [ "${status}" -eq 1 ]
  [ "$(comment_count)" -eq 0 ]
  [ "$(body_of_5)" = "${criteria_body}" ]
}

@test "in Japanese the decisions section has a Japanese heading, note, and label" {
  export GIT_CONFIG_VALUE_0=ja
  issue "## 背景

書き出しが黙って失敗する。" '[]'

  run bash "${oe}" question o/r 5 --request "フラグ名を --force に変える"

  [ "${status}" -eq 0 ]
  [ "$(body_of_5)" = "## 背景

書き出しが黙って失敗する。

## 決定事項

このIssueの質問にエンジニアが出した決定と、エンジニアが頼んだ変更です。各決定は矛盾する基準より優先し、後の決定は先の決定より優先します。各依頼はそれ自体が基準です。

- 依頼: フラグ名を --force に変える" ]
}

@test "an empty request is refused and writes nothing" {
  issue "${criteria_body}" '[]'

  run bash "${oe}" question o/r 5 --request "  "

  [ "${status}" -eq 2 ]
  [ "$(comment_count)" -eq 0 ]
  [ "$(body_of_5)" = "${criteria_body}" ]
}

# Refusing

@test "an Issue that waits on the person on a hold refuses a request and writes no comment and no body change" {
  issue "${criteria_body}" "[${hold_comment}]"

  run --separate-stderr bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 5 ]
  [ "$(comment_count)" -eq 1 ]
  [ "$(body_of_5)" = "${criteria_body}" ]
}

@test "an Issue that waits on the person on a question refuses a request" {
  issue "${criteria_body}" '[{"by": "OWNER", "at": "07:30", "body": "<!-- oe:question -->\nDecision: x"}]'

  run --separate-stderr bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 5 ]
  [ "$(comment_count)" -eq 1 ]
  [ "$(body_of_5)" = "${criteria_body}" ]
}

@test "an Owner's marker that is live refuses a request and writes nothing" {
  issue "${criteria_body}

$(marker owner 07:50)" '[]'
  before="$(body_of_5)"

  run --separate-stderr bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 6 ]
  [ "$(comment_count)" -eq 0 ]
  [ "$(body_of_5)" = "${before}" ]
}

@test "a Verifier's marker that is live refuses a request and writes nothing" {
  issue "${criteria_body}

$(marker verifier 07:50 "${pr50}")" '[]' '[]'
  before="$(body_of_5)"

  run --separate-stderr bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 6 ]
  [ "$(comment_count)" -eq 0 ]
  [ "$(body_of_5)" = "${before}" ]
}

@test "a marker that ended more than 2 minutes ago, with no result, accepts a request" {
  issue "${criteria_body}

$(marker owner 07:20 '' id)" "$(end_records 07:40)"

  run bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 0 ]
}

@test "a marker that ended less than 2 minutes ago, with no result, refuses a request" {
  issue "${criteria_body}

$(marker owner 07:20 '' id)" "$(end_records 07:59)"

  run --separate-stderr bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 6 ]
}

@test "an Owner's marker takes the head's commit time as its push when repository activity lists none, as oe ready does" {
  jq -n --arg body "${criteria_body}

$(marker owner 07:30)" '{issues: [{number: 5, branch: true, body: $body,
    pull_requests: [{number: 50, opened: "07:10", committed: "07:45", no_activity: true, checks: {test: "success"}}]}]}' >"${OE_GITHUB}"
  [ "$(action_of_5)" = start-verifier ]

  run bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 0 ]
}

@test "an Owner's marker whose head was committed before its start and has no activity entry stays live" {
  jq -n --arg body "${criteria_body}

$(marker owner 07:30)" '{issues: [{number: 5, branch: true, body: $body,
    pull_requests: [{number: 50, opened: "07:10", committed: "07:20", no_activity: true, checks: {test: "success"}}]}]}' >"${OE_GITHUB}"

  run --separate-stderr bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 6 ]
  [ "$(comment_count)" -eq 0 ]
}

@test "the refusal for a live marker says the marker is live, not that an agent works" {
  issue "${criteria_body}

$(marker owner 07:50)" '[]'

  run --separate-stderr bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 6 ]
  [ "${stderr}" != "${stderr#*working marker of Issue #5 is live}" ]
}

@test "a marker with no end time that is older than 6 hours accepts a request" {
  issue "${criteria_body}

$(printf '<!-- oe:working role=owner at=2027-01-15T01:00:00Z session=s1 -->')" '[]'

  run bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 0 ]
}

@test "an Owner's marker whose PR head was pushed after its start gave its result, so a request is accepted" {
  issue "${criteria_body}

$(marker owner 07:05)" '[]' '[]'

  run bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 0 ]
}

@test "a Verifier's marker whose SHA has a verdict gave its result, so a request is accepted" {
  issue "${criteria_body}

$(marker verifier 07:15 "${pr50}")" '[]' '["success"]'

  run bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 0 ]
}

@test "a marker older than the latest answer holds nothing, so a request is accepted" {
  issue "${criteria_body}

$(marker owner 07:20)" '[{"by": "OWNER", "at": "07:30", "body": "<!-- oe:answer -->\nA. Keep it"}]'

  run bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 0 ]
}

@test "a request is accepted on an Issue that waited on the person and was answered" {
  issue "${criteria_body}" "[${hold_comment}, {\"by\": \"OWNER\", \"at\": \"07:40\", \"body\": \"<!-- oe:answer -->\nTry again\"}]"

  run bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 0 ]
}

# Agreeing with oe ready

@test "oe ready and oe question read the same Issues alike: waiting on the person, held by a live marker, or free after its result" {
  # A Verifier's marker started after the re-run request in Issue 9, whose only verdict is older than that request.
  jq -n --arg owner "$(marker owner 07:40)" --arg judged "$(marker verifier 07:15 "${pr50%50}80")" --arg rejudging "$(marker verifier 07:45 "${pr50%50}90")" \
    --argjson hold "${hold_comment}" '
    def pr($number; $verdicts): [{number: $number, opened: "07:10", checks: {test: "success"}, verdicts: $verdicts}];
    {issues: [
      {number: 5, branch: true, comments: [$hold]},
      {number: 6, branch: true, body: $owner, pull_requests: pr(60; [])},
      {number: 7, branch: true, body: $owner, comments: [$hold, {by: "OWNER", at: "07:35", body: "<!-- oe:answer -->\nTry again"}],
        pull_requests: [pr(70; [])[0] + {committed: "07:50", no_activity: true}]},
      {number: 8, branch: true, body: $judged, pull_requests: pr(80; ["success"])},
      {number: 9, branch: true, body: $rejudging, comments: [$hold, {by: "OWNER", at: "07:40", body: "<!-- oe:rerun -->\nAgain"}],
        pull_requests: pr(90; ["failure"])}
    ]}' >"${OE_GITHUB}"

  actions="$(bash "${oe}" ready o/r 1 | cut -f 1,2)"
  requests="$(for n in 5 6 7 8 9; do
    code=0
    bash "${oe}" question o/r "${n}" --request "Rename the flag" >/dev/null 2>&1 || code=$?
    printf '%s\t%s\n' "${n}" "${code}"
  done)"

  # Exit 5 refuses a request because the Issue waits on the person, 6 because its marker is live, and 0 accepts it.
  [ "${actions}" = $'5\twait-answer\n6\twait-agent\n7\tstart-verifier\n8\twait-merge\n9\twait-agent' ]
  [ "${requests}" = $'5\t5\n6\t6\n7\t0\n8\t0\n9\t6' ]
}

# oe ready

@test "a request that oe question writes after the push of the PR's head makes oe ready start an Owner" {
  issue "${criteria_body}" '[]' '[]'
  [ "$(action_of_5)" = start-verifier ]

  run bash "${oe}" question o/r 5 --request "Rename the flag"

  [ "${status}" -eq 0 ]
  [ "$(action_of_5)" = start-owner ]
}

@test "oe ready starts an Owner when a request is newer than the push of the PR's head" {
  issue "${criteria_body}" '[{"by": "OWNER", "at": "07:30", "body": "<!-- oe:request -->\nRename the flag"}]' '[]'

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of_5)" = start-owner ]
}

@test "oe ready starts no Owner for a request older than the push of the PR's head" {
  issue "${criteria_body}" '[{"by": "OWNER", "at": "07:05", "body": "<!-- oe:request -->\nRename the flag"}]' '[]'

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of_5)" = start-verifier ]
}

@test "oe ready ignores a request from an author that is not trusted" {
  issue "${criteria_body}" '[{"by": "NONE", "at": "07:30", "body": "<!-- oe:request -->\nRename the flag"}]' '[]'

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of_5)" = start-verifier ]
}

@test "an Issue with an Owner's question followed by a request still waits on the person" {
  issue "${criteria_body}" '[{"by": "OWNER", "at": "07:30", "body": "<!-- oe:question -->\nDecision: x"}, {"by": "OWNER", "at": "07:40", "body": "<!-- oe:request -->\nRename the flag"}]' '[]'

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of_5)" = wait-answer ]
}

@test "a request newer than a live working marker neither ends it nor starts an Owner" {
  issue "${criteria_body}

$(marker owner 07:20)" '[{"by": "OWNER", "at": "07:40", "body": "<!-- oe:request -->\nRename the flag"}]' '[]'

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of_5)" = wait-agent ]
}

@test "a failure verdict newer than a re-run request holds the Issue, and a request after the re-run request is an answer that allows one repair" {
  jq -n '{issues: [{number: 5, branch: true,
    comments: [{by: "OWNER", at: "07:30", body: "<!-- oe:hold -->\nfailure verdict"}, {by: "OWNER", at: "07:40", body: "<!-- oe:rerun -->\nAgain"}],
    pull_requests: [{number: 50, opened: "07:10", pushed: "07:52", checks: {test: "success"}, verdicts: [{state: "failure", at: "07:55"}]}]}]}' >"${OE_GITHUB}"
  [ "$(action_of_5)" = hold ]

  jq '.issues[0].comments += [{by: "OWNER", at: "07:50", body: "<!-- oe:request -->\nRename the flag"}]' "${OE_GITHUB}" >"${OE_GITHUB}.new"
  mv "${OE_GITHUB}.new" "${OE_GITHUB}"

  [ "$(action_of_5)" = start-owner ]
}

@test "a re-run request newer than a request withdraws it, so the head gets a Verifier and no Owner" {
  issue "${criteria_body}" '[{"by": "OWNER", "at": "07:30", "body": "<!-- oe:request -->\nRename the flag"}, {"by": "OWNER", "at": "07:40", "body": "<!-- oe:question -->\nDecision: x"}]' '[]'
  [ "$(action_of_5)" = wait-answer ]

  jq '.issues[0].comments += [{by: "OWNER", at: "07:50", body: "<!-- oe:rerun -->\nJudge it as it is"}]' "${OE_GITHUB}" >"${OE_GITHUB}.new"
  mv "${OE_GITHUB}.new" "${OE_GITHUB}"

  [ "$(action_of_5)" = start-verifier ]
}

@test "a request resets the repair cap of commits with a failed check" {
  jq -n '{issues: [{number: 5, branch: true,
    pull_requests: [{number: 50, opened: "07:00", committed: "07:40", pushed: "07:40", checks: {test: "failure"},
      commits: [{sha: "1111111111111111111111111111111111111111", committed: "07:10", checks: {test: "failure"}},
        {sha: "3333333333333333333333333333333333333333", committed: "07:30", checks: {lint: "failure"}}]}]}]}' >"${OE_GITHUB}"
  [ "$(action_of_5)" = hold ]

  jq '.issues[0].comments = [{by: "OWNER", at: "07:50", body: "<!-- oe:request -->\nRename the flag"}]' "${OE_GITHUB}" >"${OE_GITHUB}.new"
  mv "${OE_GITHUB}.new" "${OE_GITHUB}"

  [ "$(action_of_5)" = start-owner ]
}
