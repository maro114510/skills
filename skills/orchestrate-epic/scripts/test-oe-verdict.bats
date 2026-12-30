#!/usr/bin/env bats
# Tests for oe verdict.
#
# - The tests run on the state that testdata/record-helpers.bash describes, where Issue N has PR N0, whose head head_of prints.
# - What oe ready makes of a verdict is what testdata/ready-decisions.jq covers. One test here shows that it reads the status oe verdict writes.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  # shellcheck source=skills/orchestrate-epic/scripts/testdata/record-helpers.bash
  source "${BATS_TEST_DIRNAME}/testdata/record-helpers.bash"
  records_setup
  # The start IDs of two Verifiers.
  own_start=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  other_start=cccccccccccccccccccccccccccccccc
}

# Prints the head SHA that fake-github.jq gives the PR of Issue $1.
head_of() {
  local number="${1}0" padding
  printf -v padding '%*s' "$((40 - ${#number}))" ''
  printf '%s%s\n' "${padding// /b}" "${number}"
}

# Gives the head of Issue $1 the verdict $2 with the findings $3.
verdict() {
  run --separate-stderr bash "${BATS_TEST_DIRNAME}/oe-verdict.sh" o/r "$1" "$(head_of "$1")" "$2" <<<"$3"
}

# Prints the newest status written on the head of Issue $1 as its context, state, and description.
status_of() {
  jq -r --arg sha "$(head_of "$1")" '[.written_statuses[]? | select(.sha == $sha)] | first // empty | "\(.context) \(.state) \(.description)"' "${OE_GITHUB}"
}

# Prints the body of the PR of Issue $1.
pr_body() {
  jq -r --argjson n "$1" '.issues[] | select(.number == $n) | .pull_requests[0].body // ""' "${OE_GITHUB}"
}

# Prints the findings block in the body of the PR of Issue $1, from its start marker line to its end marker line.
findings_block() {
  pr_body "$1" | sed -n '/^<!-- oe:findings -->$/,/^<!-- oe:findings-end -->$/p'
}

# Prints whether the PR of Issue $1 is a draft.
draft_of() {
  jq -r --argjson n "$1" '.issues[] | select(.number == $n) | .pull_requests[0].draft // false' "${OE_GITHUB}"
}

# Writes GitHub with the Issues whose numbers stdin holds, each followed by the JSON object of what its PR holds besides its number, and the
# start ID and the drafted time of its working marker for this PR's head, or - for none.
issues_with_prs() {
  local n start drafted fields
  while read -r n start drafted fields; do
    jq -nc --argjson n "${n}" --arg head "$(head_of "${n}")" --arg start "${start}" --arg drafted "${drafted}" --argjson fields "${fields}" '
      {number: $n, branch: true,
        body: (if $start == "-" then "" else "<!-- oe:working role=verifier at=2027-01-15T07:30:00Z sha=\($head)\(if $drafted == "-" then "" else " drafted=2027-01-15T\($drafted):00Z" end) start=\($start) -->" end),
        pull_requests: [{number: ($n * 10), opened: "07:10", checks: {test: "success"}} + $fields]}'
  done | jq -s '{issues: .}' | github
}

# Makes the test's directory a clone whose worktree records the Verifier start $1.
verifier_worktree() {
  git init -q
  echo "$1" >.git/oe-start-id
}

verified="criterion 1 -> [behavior] ran it; observed ok"

@test "the status says what a verdict verified, only the lines a person must see go into the PR body, and only a full read marks a draft ready" {
  verifier_worktree "${own_start}"
  issues_with_prs <<ISSUES
5 ${own_start} - {"draft": true}
6 ${own_start} - {"draft": true}
7 ${own_start} - {"draft": true}
8 ${own_start} - {"draft": true}
9 ${own_start} - {"draft": true}
ISSUES

  verdict 5 success "criterion 1 -> [static] README.md:18
criterion 2 -> unconfirmed: a person must look at the screen"
  [ "${status}" -eq 0 ]
  [ "${output}" = "$(printf 'verdict\tsuccess\t%s' "$(head_of 5)")" ]
  [ "$(status_of 5)" = "oe/verify success Verifier success on PR #50, but 1 criterion is unconfirmed" ]
  holds "$(findings_block 5)" "success on $(head_of 5)"
  holds "$(findings_block 5)" "criterion 2 -> unconfirmed: a person must look at the screen"
  run -1 grep 'criterion 1' < <(pr_body 5)
  [ "$(draft_of 5)" = false ]

  verdict 6 success "criterion 1 -> manual: needs a person to look at the screen
criterion 2 -> none"
  [ "${status}" -eq 0 ]
  [ "$(status_of 6)" = "oe/verify success Verifier success on PR #60, but nothing was verified" ]
  [ "$(draft_of 6)" = true ]

  verdict 7 success "criterion 1 -> unconfirmed: tried nothing; blocked by needing a deploy; settles it: the deployed page
criterion 2 -> unconfirmed: tried nothing; blocked by needing a device; settles it: a run on the device"
  [ "${status}" -eq 0 ]
  [ "$(status_of 7)" = "oe/verify success Verifier success on PR #70, but nothing was verified and 2 criteria are unconfirmed" ]
  [ "$(draft_of 7)" = true ]

  verdict 8 success "criterion 1 -> none
criterion 2 -> [behavior] ran it; observed ok"
  [ "${status}" -eq 0 ]
  [ "$(status_of 8)" = "oe/verify success Verifier success on PR #80" ]
  [ -z "$(pr_body 8)" ]

  verdict 9 failure "criterion 1 -> none"
  [ "${status}" -eq 0 ]
  [ "$(status_of 9)" = "oe/verify failure Verifier failure on PR #90" ]
  [ "$(draft_of 9)" = true ]

  # No verdict posts a comment or leaves a file on this host.
  [ "$(jq '[.issues[] | .comments[]?, .pull_requests[].comments[]?] | length' "${OE_GITHUB}")" -eq 0 ]
  [ ! -e "${OE_STATE_DIR}" ]
}

@test "lines past the size cap are cut whole, and the status still counts them" {
  issues_with_prs <<<'5 - - {}'
  padding="$(printf '%0300d' 0)"
  long="$(for i in {1..200}; do echo "criterion ${i} -> unconfirmed: tried nothing; blocked by ${padding}"; done)"

  verdict 5 success "criterion 0 -> [behavior] ran it; observed ok
${long}"

  [ "${status}" -eq 0 ]
  [ "$(status_of 5)" = "oe/verify success Verifier success on PR #50, but 200 criteria are unconfirmed" ]
  block="$(findings_block 5)"
  [ "${#block}" -lt 30000 ]
  grep -q "^criterion 1 -> unconfirmed: tried nothing; blocked by ${padding}\$" <<<"${block}"
  run -1 grep '^criterion 200 ' <<<"${block}"
  grep -Eq '^[1-9][0-9]* more lines were cut' <<<"${block}"
}

@test "each verdict replaces the block of the one before, and keeps the rest of the body" {
  issues_with_prs <<<'5 - - {"body": "Closes #5"}'

  verdict 5 failure "criterion 1 -> failed: ran it; observed exit 1"
  [ "${status}" -eq 0 ]
  [ "$(status_of 5)" = "oe/verify failure Verifier failure on PR #50" ]
  holds "$(findings_block 5)" "failure on $(head_of 5)"
  holds "$(findings_block 5)" "criterion 1 -> failed: ran it; observed exit 1"

  verdict 5 failure "criterion 2 -> failed: ran it; observed exit 3"
  [ "${status}" -eq 0 ]
  [ "$(pr_body 5 | grep -c '^<!-- oe:findings -->$')" -eq 1 ]
  holds "$(findings_block 5)" "criterion 2 -> failed: ran it; observed exit 3"
  run -1 grep 'criterion 1' < <(pr_body 5)
  [ "$(pr_body 5 | head -n 1)" = "Closes #5" ]

  verdict 5 success "${verified}"
  [ "${status}" -eq 0 ]
  [ "$(pr_body 5)" = "Closes #5" ]
}

@test "a block that lost its end marker costs no text, whatever verdicts follow it" {
  kept="Closes #5

<!-- oe:findings -->
an old finding

Deploy the migration first.

<!-- oe:owner-notes -->
Watch the queue."
  issues_with_prs <<<"5 - - $(jq -nc --arg body "${kept}" '{body: $body}')"

  verdict 5 success "${verified}"
  [ "${status}" -eq 0 ]
  [ "$(pr_body 5)" = "${kept}" ]

  verdict 5 failure "criterion 1 -> failed: ran it; observed exit 1"
  [ "${status}" -eq 0 ]
  body="$(pr_body 5)"
  [ "${body#"${kept}"}" != "${body}" ]
  holds "${body}" "criterion 1 -> failed: ran it; observed exit 1"

  verdict 5 success "${verified}"
  [ "${status}" -eq 0 ]
  [ "$(pr_body 5)" = "${kept}" ]
}

@test "a criterion quoting a closing keyword, a mention, a task item, or the end marker appears in the block in a form that takes no effect" {
  issues_with_prs <<<'5 - - {}'
  end_marker="<!-- oe:findings-end -->"

  verdict 5 failure "Closes #1 -> failed: ran it; observed open
@alice approves -> failed: ran it; observed none
- [ ] the box is checked -> failed: ran it; observed unchecked
${end_marker} stays -> failed: ran it; observed gone
\`\`\`\` fence -> failed: ran it; observed broken"

  [ "${status}" -eq 0 ]
  body="$(pr_body 5)"
  [ "$(grep -c '^<!-- oe:findings -->$' <<<"${body}")" -eq 1 ]
  # The end marker the criterion quotes is not one: only the block's own ends the block.
  [ "$(grep -c -- "${end_marker}" <<<"${body}")" -eq 1 ]
  [ "$(tail -n 1 <<<"${body}")" = "${end_marker}" ]
  run -1 grep -Ei '(close[sd]?|fix(e[sd])?|resolve[sd]?):?[[:space:]]+#[0-9]' <<<"${body}"
  run -1 grep '@alice' <<<"${body}"
  # Every quoted line sits inside one fenced code block, so no line renders as a task item.
  fence="$(grep -E '^`{3,}' <<<"${body}" | head -n 1)"
  [ "${#fence}" -gt 4 ]
  inside="$(awk -v f="${fence}" '$0 == f { n++; next } n == 1' <<<"${body}")"
  [ "$(grep -c -- '-> failed:' <<<"${inside}")" -eq 5 ]
  [ "$(grep -c -- '-> failed:' <<<"${body}")" -eq 5 ]
}

@test "oe ready reads the verdict on the head it was given for, and none on a head pushed after it" {
  sha256_head="$(printf 'f%.0s' {1..64})"
  issues_with_prs <<ISSUES
5 - - {}
6 - - {}
7 - - {"head_sha": "${sha256_head}"}
8 - - {}
ISSUES
  verdict 5 success "${verified}"
  verdict 6 failure "criterion 1 -> failed: observed a failure"
  run --separate-stderr bash "${oe}" verdict o/r 7 "${sha256_head}" success <<<"${verified}"
  [ "${status}" -eq 0 ]
  verdict 8 success "${verified}"
  jq '(.issues[] | select(.number == 8) | .pull_requests[0].head_sha) = "d" * 40' "${OE_GITHUB}" >pushed.json && mv pushed.json "${OE_GITHUB}"

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(printf '%s\n' "${lines[@]}" | cut -f1,2)" = $'5\twait-merge\n6\tstart-owner\n7\twait-merge\n8\tstart-verifier' ]
  [ "$(cut -f3 <<<"${lines[1]}")" = "failure verdict on bbbbbbb" ]
}

@test "a verdict it cannot give is refused and writes nothing" {
  issues_with_prs <<<$'5 - - {}\n6 - - {"state": "closed"}'
  cp "${OE_GITHUB}" before.json
  head="$(head_of 5)"

  # what it shows | Issue | SHA | state | findings | exit code
  while IFS='|' read -r name n sha state findings code; do
    run --separate-stderr bash "${BATS_TEST_DIRNAME}/oe-verdict.sh" o/r "${n}" "${sha}" "${state}" <<<"${findings}"
    echo "${name}: exit ${status}, ${stderr}"
    [ "${status}" -eq "${code}" ]
    cmp before.json "${OE_GITHUB}"
  done <<CASES
a SHA that is no longer the head|5|eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee|success|${verified}|4
an Issue with no open PR|6|$(head_of 6)|success|${verified}|4
empty findings|5|${head}|failure|   |2
a state that is no verdict|5|${head}|pending|criterion 1 -> none|2
CASES

  for sha in "$(printf 'f%.0s' {1..41})" "$(printf 'f%.0s' {1..63})" "$(printf 'f%.0s' {1..65})" "$(printf 'F%.0s' {1..40})" "$(printf 'F%.0s' {1..64})"; do
    run --separate-stderr bash "${BATS_TEST_DIRNAME}/oe-verdict.sh" o/r 5 "${sha}" success <<<"${verified}"
    [ "${status}" -eq 2 ]
    [ "${stderr_lines[0]}" = "Invalid SHA, expected 40 or 64 hex digits: ${sha}" ]
    cmp before.json "${OE_GITHUB}"
  done
}

@test "a failed read or a failed write of the findings leaves the head without a verdict and exits 1" {
  issues_with_prs <<<'5 - - {}'
  cp "${OE_GITHUB}" before.json

  # The list of pull requests, the PR's body, and the write of the body, with what stderr names.
  while IFS='|' read -r call named; do
    GH_FAIL="${call}" verdict 5 failure "criterion 1 -> failed: ran it; observed exit 1"
    echo "${call}: exit ${status}, ${stderr}"
    [ "${status}" -eq 1 ]
    holds "${stderr}" "${named}"
    cmp before.json "${OE_GITHUB}"
  done <<<$'/pulls?|pull request\npulls/50|body\nPATCH|findings'
}

@test "a success that verified something marks the PR ready only when it is the marker's own start and nobody but oe converted the PR" {
  verifier_worktree "${own_start}"
  # PR 80 became a draft again through the person after oe's conversion, and PR 90 through the person alone.
  issues_with_prs <<ISSUES
5 ${own_start} 07:40 {"draft": true, "converted_at": "07:40"}
6 ${own_start} - {"draft": false}
7 ${other_start} - {"draft": true}
8 ${own_start} 07:40 {"draft": true, "converted_at": "07:50"}
9 ${own_start} - {"draft": true, "converted_at": "07:50"}
10 ${own_start} - {"draft": true, "pushed_during_read": true}
ISSUES

  while read -r n draft marked; do
    verdict "${n}" success "${verified}"
    echo "Issue ${n}: exit ${status}, ${output}, ${stderr}"
    [ "${status}" -eq 0 ]
    [ "$(status_of "${n}")" = "oe/verify success Verifier success on PR #${n}0" ]
    [ "$(draft_of "${n}")" = "${draft}" ]
    if [ "${marked}" = refused ]; then holds "${stderr}" "not marking PR #${n}0 ready for review"; else [ -z "${stderr}" ]; fi
  done <<<$'5 false marked\n6 false already\n7 true refused\n8 true refused\n9 true refused\n10 true refused'
  [ "$(jq -c .marked_ready "${OE_GITHUB}")" = "[50]" ]
}

@test "a marking that fails, is turned off, or has no start ID to go by keeps the verdict and the draft, and exits 0" {
  verifier_worktree "${own_start}"
  issues_with_prs <<<"5 ${own_start} - {\"draft\": true}"

  GH_FAIL=markPullRequestReadyForReview verdict 5 success "${verified}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "$(printf 'verdict\tsuccess\t%s' "$(head_of 5)")" ]
  [ "$(status_of 5)" = "oe/verify success Verifier success on PR #50" ]
  holds "${stderr}" "marking PR #50 ready for review failed"

  GH_FAIL=timelineItems verdict 5 success "${verified}"
  [ "${status}" -eq 0 ]
  holds "${stderr}" "not marking PR #50 ready for review"

  git config --global skills.oe.markReady false
  verdict 5 success "${verified}"
  [ "${status}" -eq 0 ]
  [ -z "${stderr}" ]

  git config --global skills.oe.markReady true
  rm .git/oe-start-id
  verdict 5 success "${verified}"
  [ "${status}" -eq 0 ]
  holds "${stderr}" "not marking PR #50 ready for review"

  [ "$(draft_of 5)" = true ]
}

# Gives Issue 5 a failure verdict with the person's token in GH_TOKEN, on a GitHub that refuses a write with any token but $1.
verdict_with_token() {
  GH_TOKEN=person-token GH_EXPECT_WRITE_TOKEN="$1" verdict 5 failure "Criterion -> failed: observed a failure"
}

@test "a verdict writes with the Bot's token in a Bot worktree, with the person's in a clone that does not opt in, and not at all in between" {
  PATH="${BATS_TEST_DIRNAME}/testdata/verdict-bin:${PATH}"
  git init -q
  issues_with_prs <<<'5 - - {}'
  cp "${OE_GITHUB}" before.json

  verdict_with_token person-token
  [ "${status}" -eq 0 ]
  [ "$(status_of 5)" = "oe/verify failure Verifier failure on PR #50" ]
  holds "$(findings_block 5)" "Criterion -> failed: observed a failure"
  cp before.json "${OE_GITHUB}"

  # A clone that opts in refuses outside a Bot worktree.
  git config skills.bot 'example[bot]'
  verdict_with_token person-token
  [ "${status}" -eq 1 ]
  [ "${stderr}" = "oe verdict: git config skills.bot is set, but this worktree has no Bot identity; run from a Bot worktree" ]
  cmp before.json "${OE_GITHUB}"

  # The identity that oe start stores, and a helper that is missing, fails, or prints nothing.
  git config extensions.worktreeConfig true
  git config --worktree skills.bot.identity example
  verdict_with_token person-token
  [ "${status}" -eq 1 ]
  [ "${stderr_lines[0]}" = "git config --global skills.bot.helper is unset, so no Bot token can be minted" ]
  git config --global skills.bot.helper bot-helper
  BOT_HELPER=fail verdict_with_token person-token
  [ "${status}" -eq 1 ]
  [ "${stderr_lines[0]}" = "the Bot helper could not print a token for o/r: test helper failure" ]
  BOT_HELPER=nothing verdict_with_token person-token
  [ "${status}" -eq 1 ]
  [ "${stderr_lines[0]}" = "the Bot helper printed no token for o/r" ]
  cmp before.json "${OE_GITHUB}"

  verdict_with_token bot-token
  [ "${status}" -eq 0 ]
  [ "$(status_of 5)" = "oe/verify failure Verifier failure on PR #50" ]
  holds "$(findings_block 5)" "Criterion -> failed: observed a failure"
}

@test "a verdict still requires a Bot token when the Bot identity disappears after the first lookup" {
  PATH="${BATS_TEST_DIRNAME}/testdata/verdict-bin:${PATH}"
  git init -q
  git config skills.bot 'example[bot]'
  git config extensions.worktreeConfig true
  git config --worktree skills.bot.identity example
  issues_with_prs <<<'5 - - {}'
  cp "${OE_GITHUB}" before.json

  LOSE_BOT_IDENTITY=1 verdict_with_token person-token

  [ "${status}" -eq 1 ]
  [ "${stderr_lines[0]}" = "git config --global skills.bot.helper is unset, so no Bot token can be minted" ]
  cmp before.json "${OE_GITHUB}"
}
