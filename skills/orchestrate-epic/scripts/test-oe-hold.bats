#!/usr/bin/env bats
# Tests for oe hold.
#
# - testdata/fake-gh.sh stands in for gh, answers every read from the test's GitHub state, and applies every write to it.
# - git config skills.lang sets the reader's language, through the environment, so the user's config never leaks in.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  bats_require_minimum_version 1.5.0
  # oe ready keeps its cache here, so the cache never outlives a test.
  export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache"
  oe="${BATS_TEST_DIRNAME}/oe"
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  printf '#!/usr/bin/env bash\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' "${BATS_TEST_DIRNAME}" >"${BATS_TEST_TMPDIR}/bin/gh"
  chmod +x "${BATS_TEST_TMPDIR}/bin/gh"
  export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
  export OE_GITHUB="${BATS_TEST_TMPDIR}/github.json"
  export OE_STATE_DIR="${BATS_TEST_TMPDIR}/state"
  # 2027-01-15 08:00 UTC
  export OE_NOW=1800000000
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  cd "${BATS_TEST_TMPDIR}" || return 1
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=skills.lang GIT_CONFIG_VALUE_0=en
  # The harness running the tests sets its own session variables, which each test that needs one sets itself.
  unset OE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID OPENCODE_SESSION_ID CLAUDECODE
  printf '%s\n' '{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "state": "closed", "opened": "07:10"}]}]}' >"${OE_GITHUB}"
}

# Prints how many comments Issue 5 has in the saved GitHub state.
comment_count() {
  jq '.issues[0].comments // [] | length' "${OE_GITHUB}"
}

@test "a hold posts its reason as one marked Issue comment, and oe ready then waits on the person with that reason" {
  run --separate-stderr bash "${oe}" hold o/r 5 "PR #50 was closed without merging"

  [ "${status}" -eq 0 ]
  [ "${output}" = $'hold\thttps://github.com/o/r/issues/5#issuecomment-1' ]
  [ "$(comment_count)" -eq 1 ]
  [ "$(jq -r '.issues[0].comments[0].body' "${OE_GITHUB}")" = "<!-- oe:hold -->
### The orchestrate-epic session holds this Issue for the person

PR #50 was closed without merging

---
Answer in the orchestrate-epic session's conversation. The session records the answer, and the next agent reads it and resumes the work." ]
  run bash "${oe}" ready o/r 1
  IFS=$'\t' read -r n action reason _ <<<"${lines[0]}"
  [ "${n} ${action}" = "5 wait-answer" ]
  [ "${reason}" = 'hold https://github.com/o/r/issues/5#issuecomment-1 has no answer yet:\nPR #50 was closed without merging' ]
}

@test "a hold carries the ID and the harness of the session that wrote it on a hidden line after its marker, which oe ready's reason leaves out" {
  CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=ses-1 run --separate-stderr bash "${oe}" hold o/r 5 "PR #50 was closed without merging"

  [ "${status}" -eq 0 ]
  [ "$(jq -r '.issues[0].comments[0].body' "${OE_GITHUB}" | sed -n 1,3p)" = "<!-- oe:hold -->
<!-- session=ses-1 harness=claude -->
### The orchestrate-epic session holds this Issue for the person" ]
  run bash "${oe}" ready o/r 1
  IFS=$'\t' read -r n action reason _ <<<"${lines[0]}"
  [ "${n} ${action}" = "5 wait-answer" ]
  [ "${reason}" = 'hold https://github.com/o/r/issues/5#issuecomment-1 has no answer yet:\nPR #50 was closed without merging' ]
}

@test "a hold leaves out of its hidden line a session ID that could break it, and names the harness alone" {
  DSH_SESSION_ID='x -->' run --separate-stderr bash "${oe}" hold o/r 5 "reason"

  [ "${status}" -eq 0 ]
  [ "$(jq -r '.issues[0].comments[0].body' "${OE_GITHUB}" | sed -n 2p)" = "<!-- harness=dsh -->" ]
}

@test "a hold from a harness oe does not know names the session ID alone" {
  CODEX_THREAD_ID=thread-1 run --separate-stderr bash "${oe}" hold o/r 5 "reason"

  [ "${status}" -eq 0 ]
  [ "$(jq -r '.issues[0].comments[0].body' "${OE_GITHUB}" | sed -n 2p)" = "<!-- session=thread-1 -->" ]
}

@test "the command oe ready prints for a hold line posts the hold" {
  run bash "${oe}" ready o/r 1
  IFS=$'\t' read -r _ action _ command _ <<<"${lines[0]}"
  [ "${action}" = hold ]

  eval "${command}" >/dev/null

  [ "$(comment_count)" -eq 1 ]
  [ "$(jq -r '.issues[0].comments[0].body' "${OE_GITHUB}" | sed -n 4p)" = "PR #50 was closed without merging" ]
}

# Holds Issue 5 with the fields of the JSON object $1 through the command oe ready prints, whose reason then starts with $2,
# and succeeds when both the comment and the wait-answer line add the decision $3 and what the person can do, $4.
asks() {
  local shown
  jq -n --argjson fields "$1" '{issues: [{number: 5, branch: true} + $fields]}' >"${OE_GITHUB}"
  eval "$(bash "${oe}" ready o/r 1 | cut -f4)" >/dev/null || return 1
  shown="$(bash "${oe}" ready o/r 1 | cut -f3)"
  case "${shown}" in *"\n$2"*"\n\n$3\n$4") ;; *) echo "${shown}" && return 1 ;; esac
  jq -r '.issues[0].comments | last | .body' "${OE_GITHUB}" | grep -Fxq -- "$4"
}

# Prints the fields of an Issue whose agent of role $1 ended with no result, with the SHA $2 for a Verifier.
no_result() {
  jq -n --arg role "$1" --arg sha "${2:+ sha=$2}" '"0123456789abcdef0123456789abcdef" as $id
    | {body: "<!-- oe:working role=\($role) at=2027-01-15T07:20:00Z\($sha) start=\($id) -->",
      comments: [{by: "OWNER", at: "07:30", body: "<!-- oe:end -->\n<!-- start=\($id) -->"}],
      pull_requests: (if $role == "owner" then [] else [{number: 50, opened: "07:10", checks: {test: "success"}}] end)}'
}

@test "each cause of a hold says what the person decides and what they can do, in the comment and in oe ready's line" {
  asks '{"pull_requests": [{"number": 50, "state": "closed", "opened": "07:10"}]}' "PR #50 was closed" \
    "Decide whether work on this Issue continues." \
    "You can: delete the Issue branch or reopen the PR on GitHub, then reply in the session to continue; or close the Issue as not planned on GitHub."
  asks '{"pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}]}' "PR #50 merged" \
    "Decide whether the merge completed the Issue." \
    "You can: close the Issue on GitHub; or, to continue the remaining work, delete the Issue branch if it holds nothing newer than the merge, then reply in the session."
  asks '{"blocked_by": [{"number": 4, "state": "not_planned"}]}' "dependency #4 closed" \
    "Decide how to go on without the dropped dependency." \
    "You can: replace or remove the dependency on GitHub, then reply in the session."
  asks "$(no_result owner)" "pr-owner started" \
    "Decide who continues the work." \
    "You can: reply in the session to have an agent try again; delete the Issue branch on GitHub, then reply in the session to start over; or finish the work yourself on GitHub, without replying in the session."
  asks "$(no_result verifier bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb50)" "pr-verify started" \
    "Decide how to finish the verification." \
    "You can: ask in the session to have the same commit judged again; reply in the session to have an agent investigate or change the work; or take over the PR on GitHub, without replying in the session."
  asks '{"pull_requests": [{"number": 50, "opened": "07:10", "committed": "07:30", "checks": {"test": "failure"}, "commits": [
    {"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "failure"}},
    {"sha": "2222222222222222222222222222222222222222", "committed": "07:20", "checks": {"test": "failure"}}]}]}' "3 commits of PR #50" \
    "Decide who repairs the PR, or whether to start over." \
    "You can: reply in the session to allow another repair; delete the Issue branch on GitHub, then reply in the session to start over; or take over the PR on GitHub, without replying in the session."
  asks '{"pull_requests": [{"number": 50, "opened": "07:10"}]}' "no checks on" \
    "Decide who fixes the missing checks." \
    "You can: reply in the session to have an agent investigate; get the checks to run on GitHub, then ask in the session to have the same commit judged; or take over the PR on GitHub, without replying in the session."
  asks '{"comments": [{"by": "OWNER", "at": "07:15", "body": "<!-- oe:rerun -->"}],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["failure"]}]}' "failure verdict on" \
    "Decide how to address the failed verification." \
    "You can: reply in the session to have an agent address the failed criteria; ask in the session to have the same commit judged again; or take over the PR on GitHub, without replying in the session."
  asks '{"pull_requests": [{"number": 50, "opened": "07:10", "draft": true, "checks": {"test": "success"}, "verdicts": ["success"]}]}' "success verdict on" \
    "Decide what the draft PR still needs." \
    "You can: reply in the session to have an agent do the remaining work; ask in the session to have the same commit judged again; or mark the PR ready for review and merge it on GitHub, without replying in the session."
}

@test "in Japanese each cause of a hold says it in Japanese" {
  export GIT_CONFIG_VALUE_0=ja
  for cause in pr-closed pr-merged dependency-dropped owner-no-result verifier-no-result repair-cap no-checks verify-failed verified-draft; do
    bash "${oe}" hold o/r 5 "reason" "${cause}" >/dev/null
    [ "$(jq -r '.issues[0].comments | last | .body' "${OE_GITHUB}" | grep -cE '^(判断すること|できること): .')" -eq 2 ]
  done
}

@test "in Japanese the hold has a Japanese heading" {
  export GIT_CONFIG_VALUE_0=ja

  run --separate-stderr bash "${oe}" hold o/r 5 "PR #50 was closed without merging"

  [ "${status}" -eq 0 ]
  [ "$(jq -r '.issues[0].comments[0].body' "${OE_GITHUB}" | sed -n 2p)" = "### orchestrate-epicのセッションがこのIssueを人の判断待ちにしました" ]
}

@test "an empty reason or a bad argument writes nothing" {
  run --separate-stderr bash "${oe}" hold o/r 5 "  "
  [ "${status}" -eq 2 ]
  run --separate-stderr bash "${oe}" hold o/r five "reason"
  [ "${status}" -eq 2 ]
  run --separate-stderr bash "${oe}" hold o/r 5 "reason" other
  [ "${status}" -eq 2 ]

  [ "$(comment_count)" -eq 0 ]
}

@test "a failed write exits 1" {
  GH_FAIL="/comments" run --separate-stderr bash "${oe}" hold o/r 5 "reason"

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}

@test "a hold for a merged PR names that PR on a hidden line after its marker, which oe ready's reason leaves out" {
  run --separate-stderr bash "${oe}" hold o/r 5 "PR #50 merged; the Issue is still open"

  [ "${status}" -eq 0 ]
  [ "$(jq -r '.issues[0].comments[0].body' "${OE_GITHUB}" | sed -n 1,3p)" = "<!-- oe:hold -->
<!-- pr=50 -->
### The orchestrate-epic session holds this Issue for the person" ]
  run bash "${oe}" ready o/r 1
  IFS=$'\t' read -r n action reason _ <<<"${lines[0]}"
  [ "${n} ${action}" = "5 wait-answer" ]
  [ "${reason}" = 'hold https://github.com/o/r/issues/5#issuecomment-1 has no answer yet:\nPR #50 merged; the Issue is still open' ]
}

@test "a hold for a merged PR puts the PR's line after the session's" {
  CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=ses-1 run --separate-stderr bash "${oe}" hold o/r 5 "PR #50 merged; the Issue is still open"

  [ "${status}" -eq 0 ]
  [ "$(jq -r '.issues[0].comments[0].body' "${OE_GITHUB}" | sed -n 1,4p)" = "<!-- oe:hold -->
<!-- session=ses-1 harness=claude -->
<!-- pr=50 -->
### The orchestrate-epic session holds this Issue for the person" ]
}

@test "a hold names no PR unless its reason is exactly the merged PR's" {
  run --separate-stderr bash "${oe}" hold o/r 5 "PR #50 merged; the Issue is still open; PR #51 was closed without merging"
  [ "${status}" -eq 0 ]
  run --separate-stderr bash "${oe}" hold o/r 5 "PR #50 was closed without merging"
  [ "${status}" -eq 0 ]

  [ "$(jq -r '.issues[0].comments[].body' "${OE_GITHUB}" | grep -c '^<!-- pr=')" -eq 0 ]
}
