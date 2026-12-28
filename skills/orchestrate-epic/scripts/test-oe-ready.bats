#!/usr/bin/env bats
# Tests for oe ready.
#
# - Each test writes the GitHub state it needs as JSON, then runs oe ready against it.
# - testdata/fake-gh.sh stands in for gh and answers every read from that state.
# - testdata/fake-github.jq lists every field of the state and its default.
# - The tests are grouped by the row of the next-action table in docs/design/orchestrate-epic.md that they cover.
# - Every test runs at 08:00 on the same day, so a working marker started at 02:00 or earlier has expired.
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
  # A person's own git config never changes what oe ready reads, such as skills.oe.markReady.
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  unset OE_WORKTREE_ROOT
  # Outside any clone, so no line reaches the version log of the clone the suite runs from.
  cd "${BATS_TEST_TMPDIR}" || return 1
  # 2027-01-15 08:00 UTC
  export OE_NOW=1800000000
  # The head SHA fake-github.jq gives PR 50.
  pr50="$(printf 'b%.0s' {1..38})50"
  # The commit of PR 50 that a Verifier judged before the head moved past it, in moved_past_marker.
  judged="$(printf '1%.0s' {1..40})"
  # The start ID of every marker that ended.
  start_id=0123456789abcdef0123456789abcdef
}

# Saves the GitHub state from stdin.
github() {
  cat >"${OE_GITHUB}"
}

# Configures $1 as the agents' bot, through the git config skills.bot that oe reads.
agent_bot() {
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=skills.bot GIT_CONFIG_VALUE_0="$1"
}

# Prints, as a JSON string, an Issue body that ends in the working marker of role $1 started at $2, HH:MM, with the SHA $3 for a Verifier,
# and a start ID when $4 is given, because only an agent that ended has an end record to find by it.
marker_body() {
  local sha="" start=""
  [ -z "${3:-}" ] || sha=" sha=$3"
  [ -z "${4:-}" ] || start=" start=${start_id}"
  printf 'Some work.\n\n<!-- oe:working role=%s at=2027-01-15T%s:00Z%s session=s1%s -->' "$1" "$2" "${sha}" "${start}" | jq -Rs .
}

# Prints, as a JSON object, the comment of the end record that oe end wrote for start_id, which GitHub timestamped at $1, HH:MM.
end_record() {
  jq -n --arg id "${start_id}" --arg at "$1" '{by: "OWNER", at: $at, body: "<!-- oe:end -->\n<!-- start=\($id) -->"}'
}

# Prints the action that oe ready gave the Issue numbered $1.
action_of() {
  printf '%s\n' "${lines[@]}" | while IFS=$'\t' read -r n action _; do
    if [ "${n}" = "$1" ]; then
      echo "${action}"
    fi
  done
}

# Prints the field $2 of the line for the Issue numbered $1, counting the Issue number as field 1.
field_of() {
  printf '%s\n' "${lines[@]}" | awk -F '\t' -v n="$1" -v f="$2" '$1 == n { print $f }'
}

# Source of truth

@test "oe ready rejects a nonnumeric OE_NOW" {
  OE_NOW='1 + 1' run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 2 ]
  [ "${stderr_lines[0]}" = 'OE_NOW must be epoch seconds' ]
}

@test "oe ready reads no file under the state directory" {
  mkdir -p "${OE_STATE_DIR}/records"
  echo 'not json' >"${OE_STATE_DIR}/records/garbage.jsonl"
  chmod 000 "${OE_STATE_DIR}"
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1
  chmod 755 "${OE_STATE_DIR}"

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "Issues come in number order" {
  github <<'JSON'
{"issues": [{"number": 7}, {"number": 5}, {"number": 6}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "${#lines[@]}" -eq 3 ]
  [ "${lines[0]%%$'\t'*}" = 5 ]
  [ "${lines[1]%%$'\t'*}" = 6 ]
  [ "${lines[2]%%$'\t'*}" = 7 ]
}

@test "every line ends with the title of its Issue, after the command" {
  github <<'JSON'
{"issues": [
  {"number": 5, "title": "Add the login form"},
  {"number": 6, "title": "Remove the old route", "closed": true},
  {"number": 7, "title": "Rename the config key", "blocked_by": [{"number": 3, "state": "open"}]}
]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "${#lines[@]}" -eq 3 ]
  [ "$(action_of 5)" = start-owner ]
  [ "$(field_of 5 5)" = "Add the login form" ]
  [ "$(field_of 6 5)" = "Remove the old route" ]
  [ "$(field_of 7 5)" = "Rename the config key" ]
}

@test "a tab or a line break in a title becomes a space, so it adds neither a field nor a line" {
  github <<'JSON'
{"issues": [{"number": 5, "title": "Fix\tthe\r\nbug"}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [ "$(field_of 5 5)" = "Fix the  bug" ]
  [ "$(awk -F '\t' '{ print NF }' <<<"${lines[0]}")" -eq 5 ]
}

@test "a title changed between two runs shows on the line of an Issue read from the cache" {
  github <<'JSON'
{"issues": [{"number": 5, "title": "Old title", "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "in_progress"}}]}]}
JSON
  export OE_READY_CACHE="${BATS_TEST_TMPDIR}/cache"
  mkdir -p "${OE_READY_CACHE}"
  run bash "${oe}" ready o/r 1
  [ "$(field_of 5 5)" = "Old title" ]
  github <<'JSON'
{"issues": [{"number": 5, "title": "New title", "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "in_progress"}}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-ci ]
  [ "$(field_of 5 5)" = "New title" ]
}

@test "a failed check on the default branch head gives each Issue the action it gets without it" {
  github <<'JSON'
{"issues": [{"number": 5, "closed": true}, {"number": 6}, {"number": 7, "blocked_by": [{"number": 6, "state": "open"}]}]}
JSON
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  without="${output}"

  github <<'JSON'
{
  "default_branch": {"checks": {"lint": "success", "test": "failure"}},
  "issues": [{"number": 5, "closed": true}, {"number": 6}, {"number": 7, "blocked_by": [{"number": 6, "state": "open"}]}]
}
JSON
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "${output}" = "${without}" ]
}

@test "every failed GitHub read exits non-zero and prints nothing" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]}]}
JSON
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]

  # The Epic read, the Issue read, the batched read of the Issue branches, the commit statuses, and the push activity.
  for read in subIssues "num=5" IssueBranches /statuses /activity; do
    # A cached Issue is not read again, so each run starts without the cache.
    rm -rf "${XDG_CACHE_HOME}"
    GH_FAIL="${read}" run --separate-stderr bash "${oe}" ready o/r 1

    [ "${status}" -eq 1 ]
    [ -z "${output}" ]
  done
}

@test "an Issue read answered with nothing exits non-zero, prints nothing, and caches nothing" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]}]}
JSON
  # A gh in front of the fake one that answers the Issue read with nothing and succeeds, and passes the rest on.
  printf '#!/usr/bin/env bash\ncase "$*" in *num=5*) exit 0 ;; esac\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' \
    "${BATS_TEST_DIRNAME}" >"${BATS_TEST_TMPDIR}/bin/gh"

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  [ -z "$(find "${XDG_CACHE_HOME}" -type f 2>/dev/null)" ]
}

@test "with a cache, a failed read of the branch heads exits non-zero and prints nothing, and the next run gives the same lines" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]}, {"number": 6}]}
JSON
  # The first run makes the cache, so the runs below read the branch heads in one batched read.
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  without="${output}"

  GH_FAIL="IssueBranches" run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "${output}" = "${without}" ]
}

@test "an Epic with more child Issues than one read holds exits 3, which no retry changes, and prints nothing" {
  github <<'JSON'
{"older_children": 1, "issues": [{"number": 5}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  case "${stderr}" in
  *"more than 1 child Issues"*) ;;
  *) return 1 ;;
  esac
}

@test "a child Issue in another repository exits 3, which no retry changes, and prints nothing" {
  github <<'JSON'
{"issues": [{"number": 5}, {"number": 6, "repository": "o/elsewhere"}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  case "${stderr}" in
  *"child Issue #6 is in o/elsewhere"*) ;;
  *) return 1 ;;
  esac
}

@test "an Issue with more dependencies than one read holds exits 3, which no retry changes, and prints nothing" {
  github <<'JSON'
{"issues": [{"number": 5, "blocked_by": [{"number": 7, "state": "completed"}], "older_blocked_by": 100}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  case "${stderr}" in
  *"Issue #5 has more dependencies than one read holds"*) ;;
  *) return 1 ;;
  esac
}

@test "a GitHub read that never returns fails oe ready within the read limit, as any failed read does" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]}]}
JSON
  read_limit=1
  seconds_for_the_other_reads=3

  for read in subIssues "num=5" IssueBranches /statuses /activity; do
    started="$(date +%s)"
    GH_HANG="${read}" OE_READ_TIMEOUT="${read_limit}" run --separate-stderr bash "${oe}" ready o/r 1

    [ "$(($(date +%s) - started))" -le "$((read_limit + seconds_for_the_other_reads))" ]
    [ "${status}" -eq 1 ]
    [ -z "${output}" ]
  done
}

# Row 1: the Issue is closed

@test "a closed Issue is done" {
  github <<'JSON'
{"issues": [{"number": 5, "closed": true}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = "done" ]
}

@test "a closed Issue with more comments than one read holds is done" {
  github <<'JSON'
{"issues": [{"number": 5, "closed": true, "branch": true, "older_comments": 150}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = "done" ]
}

# Row 2: a hold or a question is newer than the latest answer

@test "the line of an Issue with an open question holds the question and the command that records its answer" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:10", "body": "<!-- oe:question -->\n### Question from the orchestrate-epic agent working on this Issue\n\nDecision: Which option?\n\nOptions:\n- A. Keep it\n  - No work.\n\n---\nAnswer in the session's conversation."}
    ]
  }]
}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  IFS=$'\t' read -r n action reason command _ <<<"${lines[0]}"
  [ "${n}" = 5 ]
  [ "${action}" = wait-answer ]
  [ "${reason}" = 'question https://github.com/o/r/issues/5#issuecomment-1 has no answer yet:\nDecision: Which option?\n\nOptions:\n- A. Keep it\n  - No work.' ]
  [ "${command}" = "bash '${oe}' question o/r 5 --answer <reply>" ]
}

@test "a hold with no later answer waits on the person and names the hold's reason" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:10", "body": "<!-- oe:hold -->\n### The orchestrate-epic session holds this Issue for the person\n\nPR #50 was closed without merging\n\n---\nAnswer in the session's conversation."}
    ],
    "pull_requests": [{"number": 50, "state": "closed", "opened": "07:00"}]
  }]
}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]
  [ "$(field_of 5 3)" = 'hold https://github.com/o/r/issues/5#issuecomment-1 has no answer yet:\nPR #50 was closed without merging' ]
  [ "$(field_of 5 4)" = "bash '${oe}' question o/r 5 --answer <reply>" ]
}

@test "a hold answered through oe no longer waits, and the answer starts an Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
      {"by": "OWNER", "at": "07:40", "body": "<!-- oe:answer -->\nRetry with a smaller batch"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["failure"]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "a marked or untrusted comment after a question does not answer it" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"},
      {"by": "MEMBER", "at": "07:20", "body": "<!-- oe:note -->\nUse option A"},
      {"by": "NONE", "at": "07:21", "body": "Use option A"},
      {"by": "CONTRIBUTOR", "at": "07:22", "body": "Use option A"}
    ]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]
}

@test "a question from the configured bot waits for the answer, and an answer it records through oe ends the wait" {
  agent_bot agent-app
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]
  }]
}
JSON
  run bash "${oe}" ready o/r 1
  [ "$(action_of 5)" = wait-answer ]

  jq '.issues[0].comments += [{"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:20", "body": "<!-- oe:answer -->\nA. Use option A"}]' \
    "${OE_GITHUB}" >"${OE_GITHUB}.new" && mv "${OE_GITHUB}.new" "${OE_GITHUB}"
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "a comment from the configured bot that is no record does not answer its question" {
  agent_bot agent-app
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"},
      {"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:20", "body": "Use option A"}
    ]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]
}

@test "an answer-shaped comment from another bot or an untrusted user does not answer the question" {
  agent_bot agent-app
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"},
      {"by": "NONE", "login": "renovate", "type": "Bot", "at": "07:20", "body": "<!-- oe:answer -->\nA. Use option A"},
      {"by": "NONE", "login": "agent-app", "type": "User", "at": "07:21", "body": "<!-- oe:answer -->\nA. Use option A"},
      {"by": "CONTRIBUTOR", "at": "07:22", "body": "<!-- oe:answer -->\nA. Use option A"}
    ]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]
}

@test "a hold or question from another bot, or from a user with the configured bot's login, is ignored" {
  agent_bot agent-app
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "NONE", "login": "renovate", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"},
      {"by": "NONE", "login": "agent-app", "type": "User", "at": "07:11", "body": "<!-- oe:hold -->\nHold it"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "with no bot configured, a question-shaped comment from a bot is ignored" {
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "an invalid configured bot login fails the read" {
  agent_bot 'bad"login'
  github <<'JSON'
{"issues": [{"number": 5}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 2 ]
  [ "${output}" != "${output#*skills.bot}" ]
}

@test "a push during the read does not hide a pending question" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [{"by": "OWNER", "at": "07:30", "body": "<!-- oe:question -->\nWhich option?"}],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "pushed_during_read": true}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]
}

# Writes GitHub with Issue 5, whose hold is followed by 120 comments, so the hold is older than the last 100, and with the fields of the JSON object $1.
old_hold() {
  jq -n --argjson fields "${1:-null}" '{issues: [{number: 5,
    comments: ([{by: "OWNER", at: "07:00", body: "<!-- oe:hold -->\nWhich option should it take?"}]
      + [range(120) | {by: "NONE", at: "07:10", body: "Any news?"}])} + ($fields // {})]}' | github
}

@test "a hold older than the last 100 comments on an Issue with no branch waits on the person" {
  old_hold

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]
}

@test "a hold older than the last 100 comments on an Issue with a PR waits on the person" {
  old_hold '{"branch": true, "pull_requests": [{"number": 50, "opened": "07:05"}]}'

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]
}

@test "a failed read of every comment exits 1 and prints nothing" {
  old_hold

  GH_FAIL="issues/5/comments" run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}

@test "a read of every comment that holds fewer comments than the Issue read exits 1 and prints nothing" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "comments": [{"by": "OWNER", "at": "07:20", "body": "<!-- oe:question -->\nWhich option?"}], "older_comments": 150}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  case "${stderr}" in
  *"holds fewer than its 151 comments"*) ;;
  *) return 1 ;;
  esac
}

# Row 3: the PR was closed without merging, or merged with the Issue open

@test "an Issue whose PR was closed without merging is held, with the command that records the hold" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "state": "closed", "opened": "07:10"}]}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "PR #50 was closed without merging" ]
  [ "$(field_of 5 4)" = "bash '${oe}' hold o/r 5 'PR #50 was closed without merging' pr-closed" ]
}

@test "an open Issue whose PR merged at the branch's current head is held" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "PR #50 merged; the Issue is still open" ]
}

# Prints, as a JSON object, the comment oe hold wrote at $2, HH:MM, for the merged PR $1, with the hidden line that names it.
merge_hold() {
  jq -n --argjson pr "$1" --arg at "$2" '{by: "OWNER", at: $at,
    body: "<!-- oe:hold -->\n<!-- pr=\($pr) -->\n### The orchestrate-epic session holds this Issue for the person\n\nPR #\($pr) merged; the Issue is still open\n\n---\nAnswer in the session."}'
}

# Prints, as a JSON object, the answer record oe question --answer wrote at $2, HH:MM, to the comment at the URL $1.
answer_to() {
  jq -n --arg url "$1" --arg at "$2" '{by: "OWNER", at: $at,
    body: "<!-- oe:answer -->\n### Answer to the question, recorded by the orchestrate-epic session\n\n\($url)\n\nB. Continue the remaining work"}'
}

# The URL of the $1-th comment on Issue 5, as the fake gives it.
comment_url() {
  echo "https://github.com/o/r/issues/5#issuecomment-$1"
}

@test "a merged PR whose branch GitHub deleted is still the PR, so its Issue is held and no Owner starts over" {
  github <<'JSON'
{"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "PR #50 merged; the Issue is still open" ]
  [ "$(field_of 5 4)" = "bash '${oe}' hold o/r 5 'PR #50 merged; the Issue is still open' pr-merged" ]
}

@test "the hold of a merged PR whose branch is gone waits for an answer until one is recorded" {
  github <<JSON
{"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
  "comments": [$(merge_hold 50 07:50)]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]
}

@test "an answer to the hold that names the merged PR releases it, so an Owner starts over" {
  github <<JSON
{"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
  "comments": [$(merge_hold 50 07:50), $(answer_to "$(comment_url 1)" 07:55)]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
  [ "$(field_of 5 3)" = "no PR yet" ]
}

@test "an answer to the hold releases the merged PR when the branch exists at another head" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "branch_sha": "$(printf 'c%.0s' {1..40})",
  "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
  "comments": [$(merge_hold 50 07:50), $(answer_to "$(comment_url 1)" 07:55)]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
  [ "$(field_of 5 3)" = "no PR yet" ]
}

@test "an answer to the hold does not release a merged PR while the branch is still at its head" {
  github <<JSON
{"issues": [{"number": 5, "branch": true,
  "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
  "comments": [$(merge_hold 50 07:50), $(answer_to "$(comment_url 1)" 07:55)]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "PR #50 merged; the Issue is still open" ]
}

@test "a trusted plain comment on the hold of a merged PR leaves the Issue waiting on the person" {
  github <<JSON
{"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
  "comments": [$(merge_hold 50 07:50), {"by": "OWNER", "at": "07:55", "body": "Please carry on."}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]
}

@test "an answer to a hold written before the merge never releases a merged PR" {
  github <<JSON
{"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
  "comments": [
    {"by": "OWNER", "at": "07:05", "body": "<!-- oe:hold -->\n### The orchestrate-epic session holds this Issue for the person\n\nan earlier hold"},
    $(answer_to "$(comment_url 1)" 07:06),
    $(merge_hold 50 07:50),
    $(answer_to "$(comment_url 1)" 07:55)]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
}

@test "an answer to an Owner's question written after the merge's hold never releases a merged PR" {
  github <<JSON
{"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
  "comments": [
    $(merge_hold 50 07:50),
    {"by": "OWNER", "at": "07:52", "body": "<!-- oe:question -->\nWhich option?"},
    $(answer_to "$(comment_url 2)" 07:55)]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "PR #50 merged; the Issue is still open" ]
}

@test "an answer to a hold that names another merged PR does not release this one" {
  github <<JSON
{"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
  "comments": [$(merge_hold 49 07:50), $(answer_to "$(comment_url 1)" 07:55)]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
}

@test "a merged PR that is not released comes before a newer PR closed without merging" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "branch_sha": "$(printf 'b%.0s' {1..38})51", "pull_requests": [
  {"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"},
  {"number": 51, "state": "closed", "opened": "07:20"}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "PR #50 merged; the Issue is still open" ]
}

@test "an open PR opened after the merge is the PR, so its Issue goes on" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [
  {"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"},
  {"number": 51, "opened": "07:45", "checks": {"test": "success"}}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "a closed PR whose head is not the branch's current head is not the PR" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{"number": 50, "state": "closed", "opened": "07:10"}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]

  github <<<"$(jq '.issues[0].branch_sha = ("c" * 40)' "${OE_GITHUB}")"
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "a shared cache override keeps each repository and Epic's actions separate" {
  export OE_READY_CACHE="${BATS_TEST_TMPDIR}/shared"
  github <<JSON
{"issues": [{"number": 5, "body": $(marker_body owner 07:30)}]}
JSON
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]

  github <<<"$(jq 'del(.issues[0].body)' "${OE_GITHUB}")"
  run bash "${oe}" ready o/other 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]

  github <<JSON
{"issues": [{"number": 5, "body": $(marker_body owner 07:30)}]}
JSON
  run bash "${oe}" ready o/other 2
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]
}

@test "an open PR is the PR even when a newer PR from the branch was closed at another head" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "branch_sha": "${pr50}",
    "pull_requests": [
      {"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"]},
      {"number": 51, "state": "closed", "opened": "07:20"}
    ]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "a merged PR from a fork with the Issue's branch name is ignored" {
  github <<'JSON'
{"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40", "from_fork": true}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "an open PR from a fork with the Issue's branch name is not the Issue's PR" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "from_fork": true}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
  ! grep -q "${pr50}\|^head 50\$" "${OE_GITHUB}.calls"
}

@test "oe ready finds the Issue's PR head without listing every open PR of the repository" {
  github <<'JSON'
{"other_open_pull_requests": 150, "issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"ci": "success"}, "verdicts": ["success"]}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
  ! grep -q '^pulls ' "${OE_GITHUB}.calls"
}

# Rows 4 and 5: dependencies

@test "an Issue whose dependency closed as not planned or duplicate is held" {
  github <<'JSON'
{
  "issues": [
    {"number": 5, "blocked_by": [{"number": 3, "state": "completed"}, {"number": 4, "state": "not_planned"}]},
    {"number": 6, "blocked_by": [{"number": 4, "state": "duplicate"}]}
  ]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "dependency #4 closed as not_planned" ]
  [ "$(action_of 6)" = hold ]
}

@test "an Issue with one open dependency waits for its dependencies" {
  github <<'JSON'
{"issues": [{"number": 5, "blocked_by": [{"number": 3, "state": "completed"}, {"number": 4, "state": "open"}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-dependencies ]
  [ "$(field_of 5 3)" = "#4 open" ]
  [ -z "$(field_of 5 4)" ]
}

@test "an Issue with no branch and every dependency completed gets an Owner with the command that starts it" {
  github <<'JSON'
{"issues": [{"number": 5, "blocked_by": [{"number": 3, "state": "completed"}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [ "$(action_of 5)" = start-owner ]
  [ "$(field_of 5 4)" = "bash '${oe}' start owner o/r 5 'no PR yet'" ]
}

# Rows 6 and 7: the working marker

@test "an Owner's marker started an hour ago, with no push or question since, waits for the agent" {
  github <<JSON
{"issues": [{"number": 5, "body": $(marker_body owner 07:00)}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]
  [ -z "$(field_of 5 4)" ]
}

@test "a Verifier's marker on the head with no verdict yet waits for the agent" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": $(marker_body verifier 07:30 "${pr50}"),
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]
}

@test "a marker with the time oe converted the PR to a draft holds the Issue as one without it does" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": "Some work.\n\n<!-- oe:working role=owner at=2027-01-15T07:30:00Z session=s1 drafted=2027-01-15T07:30:00Z start=${start_id} -->",
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]
}

@test "a Verifier's marker on a 64-digit head of a SHA-256 repository with no verdict yet waits for the agent" {
  sha256_head="$(printf 'f%.0s' {1..64})"
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": $(marker_body verifier 07:30 "${sha256_head}"),
    "pull_requests": [{"number": 50, "head_sha": "${sha256_head}", "opened": "07:10", "checks": {"test": "success"}}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]
}

@test "a Verifier's marker whose SHA has 41 or 63 digits is no marker, so the head still gets a Verifier" {
  digits_41="$(printf 'b%.0s' {1..41})"
  digits_63="$(printf 'b%.0s' {1..63})"

  for marker_sha in "${digits_41}" "${digits_63}"; do
    github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": $(marker_body verifier 07:30 "${marker_sha}"),
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
  }]
}
JSON

    run bash "${oe}" ready o/r 1

    [ "${status}" -eq 0 ]
    [ "$(action_of 5)" = start-verifier ]
  done
}

@test "an Owner's marker whose PR head was pushed after it has its result, so CI decides" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": $(marker_body owner 07:00),
    "pull_requests": [{"number": 50, "opened": "07:30", "checks": {"test": "in_progress"}}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-ci ]
}

@test "an Owner's marker whose PR head was pushed before it has no result yet" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": $(marker_body owner 07:30),
    "comments": [
      {"by": "OWNER", "at": "07:15", "body": "<!-- oe:hold -->\nchecks failed"},
      {"by": "OWNER", "at": "07:20", "body": "<!-- oe:answer -->\nFix the test"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "failure"}}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]
}

@test "a Verifier's marker whose SHA got a verdict has its result" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": $(marker_body verifier 07:30 "${pr50}"),
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "an answer newer than a live marker ends it, so the answer starts the next agent" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "body": $(marker_body owner 07:30),
    "comments": [
      {"by": "OWNER", "at": "07:10", "body": "<!-- oe:hold -->\nno result"},
      {"by": "OWNER", "at": "07:40", "body": "<!-- oe:answer -->\nTry again"}
    ]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "an Owner's marker with no end time waits at 2 hours and at 2 hours 9 minutes, and is held as expired at 2 hours 10 minutes" {
  for started in 06:00 05:51; do
    github <<JSON
{"issues": [{"number": 5, "updated": "${started}", "body": $(marker_body owner "${started}")}]}
JSON

    run bash "${oe}" ready o/r 1

    [ "${status}" -eq 0 ]
    [ "$(action_of 5)" = wait-agent ]
  done
  github <<JSON
{"issues": [{"number": 5, "updated": "05:50", "body": $(marker_body owner 05:50)}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "pr-owner started at 2027-01-15T05:50:00Z and gave no result within 2 hours and 10 minutes" ]
}

@test "a Verifier's marker with no end time waits at 2 hours and at 2 hours 9 minutes, and is held as expired at 2 hours 10 minutes" {
  for started in 06:00 05:51; do
    github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "updated": "${started}",
    "body": $(marker_body verifier "${started}" "${pr50}"),
    "pull_requests": [{"number": 50, "opened": "01:40", "checks": {"test": "success"}}]
  }]
}
JSON

    run bash "${oe}" ready o/r 1

    [ "${status}" -eq 0 ]
    [ "$(action_of 5)" = wait-agent ]
  done
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "updated": "05:50",
    "body": $(marker_body verifier 05:50 "${pr50}"),
    "pull_requests": [{"number": 50, "opened": "01:40", "checks": {"test": "success"}}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
}

@test "an Owner's marker whose end was 2 minutes ago with no push or question since is held as ended" {
  github <<JSON
{"issues": [{"number": 5, "body": $(marker_body owner 07:00 "" id), "comments": [$(end_record 07:58)]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "pr-owner started at 2027-01-15T07:00:00Z, ended at 2027-01-15T07:58:00Z, and gave no result" ]
}

@test "an Owner's marker whose end was 1 minute ago with no push or question since waits for the agent" {
  github <<JSON
{"issues": [{"number": 5, "body": $(marker_body owner 07:00 "" id), "comments": [$(end_record 07:59)]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]
}

@test "a Verifier's marker whose end was 2 minutes ago with no verdict is held as ended, and 1 minute ago it waits" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "updated": "07:58",
    "body": $(marker_body verifier 07:30 "${pr50}" id),
    "comments": [$(end_record 07:58)],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]

  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "updated": "07:59",
    "body": $(marker_body verifier 07:30 "${pr50}" id),
    "comments": [$(end_record 07:59)],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]
}

@test "an ended Owner's marker whose PR head was pushed after its start gives its result and holds nothing, so CI decides" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": $(marker_body owner 07:00 "" id),
    "comments": [$(end_record 07:30)],
    "pull_requests": [{"number": 50, "opened": "07:20", "checks": {"test": "in_progress"}}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-ci ]
}

@test "an ended Verifier's marker whose SHA got a verdict gives its result and holds nothing" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": $(marker_body verifier 07:00 "${pr50}" id),
    "comments": [$(end_record 07:30)],
    "pull_requests": [{"number": 50, "opened": "06:50", "checks": {"test": "success"}, "verdicts": ["success"]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

# Prints, as JSON, an Issue whose Verifier marker started at 07:30 on the commit judged, which the head pushed at 07:40 moved past,
# with the comments $1, the head's check result $2, and the oe/verify states $3 on the commit judged.
moved_past_marker() {
  cat <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": $(marker_body verifier 07:30 "${judged}" id),
    "comments": [$1],
    "pull_requests": [{
      "number": 50, "opened": "07:10", "committed": "07:40", "pushed": "07:40", "checks": {"test": "$2"},
      "commits": [{"sha": "${judged}", "committed": "07:20", "checks": {"test": "success"}, "verdicts": $3}]
    }]
  }]
}
JSON
}

@test "a Verifier's marker whose SHA got a verdict before the head moved gives its result, so the new head gets CI and a Verifier" {
  moved_past_marker "" in_progress '[{"state": "success", "at": "07:35"}]' | github
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-ci ]

  moved_past_marker "" success '[{"state": "success", "at": "07:35"}]' | github
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "a Verifier's marker whose SHA got no verdict before the head moved waits for the agent, and is held once it ended" {
  moved_past_marker "" success '[{"state": "pending", "at": "07:35"}]' | github
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]

  moved_past_marker "$(end_record 07:58)" success '[{"state": "pending", "at": "07:35"}]' | github
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "pr-verify started at 2027-01-15T07:30:00Z, ended at 2027-01-15T07:58:00Z, and gave no result" ]
}

@test "a failed read of the statuses of a Verifier marker's SHA that is no longer the head exits non-zero and prints nothing" {
  moved_past_marker "" success '[{"state": "success", "at": "07:35"}]' | github

  GH_FAIL="commits/${judged}/statuses" run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}

@test "with a cache, a verdict that lands on a Verifier marker's SHA after the head moved is seen at the next run" {
  export OE_READY_CACHE="${BATS_TEST_TMPDIR}/cache"
  mkdir -p "${OE_READY_CACHE}"
  moved_past_marker "" success '[]' | github
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]

  moved_past_marker "" success '[{"state": "success", "at": "07:50"}]' | github
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "an Owner's marker that started over 2 hours and 10 minutes ago but ended 1 minute ago still waits for the agent" {
  github <<JSON
{"issues": [{"number": 5, "body": $(marker_body owner 01:00 "" id), "comments": [$(end_record 07:59)]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]
}

@test "an answer newer than an ended marker starts the next agent, whatever the end time" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "body": $(marker_body owner 07:00 "" id),
    "comments": [
      $(end_record 07:59),
      {"by": "OWNER", "at": "06:50", "body": "<!-- oe:hold -->\nno result"},
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:answer -->\nTry again"}
    ]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "a malformed marker line is no marker" {
  github <<'JSON'
{"issues": [{"number": 5, "body": "Work.\n\n<!-- oe:working role=owner at=yesterday -->"}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "a marker with a well-formed inline end time is no marker, because no oe command writes that field" {
  github <<'JSON'
{"issues": [{"number": 5, "body": "Work.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z ended=2027-01-15T07:30:00Z -->"}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "a marker whose end time is malformed is no marker" {
  github <<'JSON'
{"issues": [{"number": 5, "body": "Work.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z ended=soon -->"}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

# Row 8: repair signals and the repair cap

@test "a failed check on the PR head gets an Owner" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"lint": "success", "test": "failure"}}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
  [ "$(field_of 5 3)" = "checks failed on bbbbbbb: test" ]
}

@test "a PR that conflicts with its base gets an Owner" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "conflicting": true}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
  [ "$(field_of 5 3)" = "PR #50 conflicts with its base" ]
}

@test "a trusted Changes requested review of the head after its push gets an Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{
      "number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"],
      "reviews": [{"by": "MEMBER", "at": "07:40", "body": "Rename this"}]
    }]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "a Changes requested review of an older head starts no Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{
      "number": 50, "opened": "07:00", "pushed": "07:40",
      "head_sha": "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
      "checks": {"test": "success"}, "verdicts": ["success"],
      "reviews": [{"by": "MEMBER", "at": "07:20", "sha": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "body": "Rename this"}]
    }]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "a trusted review-thread comment after the head's push gets an Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{
      "number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"],
      "thread_comments": [{"by": "COLLABORATOR", "at": "07:40", "body": "This leaks the token"}]
    }]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "a review-thread comment from before the head's push starts no Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{
      "number": 50, "opened": "07:10", "pushed": "07:50", "checks": {"test": "success"}, "verdicts": ["success"],
      "thread_comments": [{"by": "COLLABORATOR", "at": "07:40", "body": "This leaks the token"}]
    }]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "untrusted, resolved, outdated, or bot-answered review threads start no Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{
      "number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"],
      "threads": [
        {"comments": [{"by": "NONE", "at": "07:40", "body": "This leaks the token"}]},
        {"resolved": true, "comments": [{"by": "COLLABORATOR", "at": "07:40", "body": "This leaks the token"}]},
        {"outdated": true, "comments": [{"by": "COLLABORATOR", "at": "07:40", "body": "This leaks the token"}]},
        {"comments": [
          {"by": "COLLABORATOR", "at": "07:40", "body": "This leaks the token"},
          {"login": "coderabbitai", "type": "Bot", "at": "07:50", "body": "Addressed in the latest push."}]}
      ]
    }]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "a review bot's finding starts no Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{
      "number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"],
      "threads": [{"comments": [{"login": "coderabbitai", "type": "Bot", "at": "07:40", "body": "_Potential issue_ | Major\nThis leaks."}]}]
    }]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "a trusted comment on the Issue with no hold or question before it starts no Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [{"by": "OWNER", "at": "07:40", "body": "Looks good so far"}],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "an answer from before the head's push starts no Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:02", "body": "<!-- oe:question -->\nWhich option?"},
      {"by": "MEMBER", "at": "07:03", "body": "<!-- oe:answer -->\nUse option A"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "a trusted plain comment on a question after the head's push leaves the Issue waiting on the person" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:question -->\nWhich option?"},
      {"by": "MEMBER", "at": "07:40", "body": "Use option A"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]
}

@test "the third commit of the PR with a failed check holds the Issue" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{
      "number": 50, "opened": "07:00", "committed": "07:40", "checks": {"test": "failure"},
      "commits": [
        {"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "failure"}},
        {"sha": "2222222222222222222222222222222222222222", "committed": "07:20", "checks": {"test": "success"}},
        {"sha": "3333333333333333333333333333333333333333", "committed": "07:30", "checks": {"lint": "failure"}}
      ]
    }]
  }]
}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "3 commits of PR #50 had a failed check since the latest answer; still: checks failed on bbbbbbb: test" ]
}

@test "two commits of the PR with a failed check still get an Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{
      "number": 50, "opened": "07:00", "committed": "07:40", "checks": {"test": "failure"},
      "commits": [{"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "failure"}}]
    }]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "commits with a failed check before the latest answer do not count toward the cap" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\n3 commits failed"},
      {"by": "OWNER", "at": "07:35", "body": "<!-- oe:answer -->\nKeep going"}
    ],
    "pull_requests": [{
      "number": 50, "opened": "07:00", "committed": "07:50", "pushed": "07:50", "checks": {"test": "failure"},
      "commits": [
        {"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "failure"}},
        {"sha": "2222222222222222222222222222222222222222", "committed": "07:20", "checks": {"test": "failure"}}
      ]
    }]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

# Prints, as a JSON array, $1 earlier commits of a PR, oldest first, from 01:00 on.
# The oldest $2 of them have a failed check, and the others passed.
earlier_commits() {
  jq -nc --argjson count "$1" --argjson failed "$2" '
    def pad: if . < 10 then "0\(.)" else "\(.)" end;
    [range(0; $count) | {sha: (("e" * (39 - ("\(.)" | length))) + "a\(.)"),
      committed: "\(1 + (. / 60 | floor) | pad):\(. % 60 | pad)",
      checks: {test: (if . < $failed then "failure" else "success" end)}}]'
}

@test "the oldest 3 of 21 commits since the latest answer with a failed check hold the Issue" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{
  "number": 50, "opened": "00:30", "committed": "07:50", "conflicting": true, "checks": {"test": "success"},
  "commits": $(earlier_commits 20 3)
}]}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "3 commits of PR #50 had a failed check since the latest answer; still: PR #50 conflicts with its base" ]
}

@test "the oldest 3 of 71 commits since the latest answer with a failed check hold the Issue" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{
  "number": 50, "opened": "00:30", "committed": "07:50", "conflicting": true, "checks": {"test": "success"},
  "commits": $(earlier_commits 70 3)
}]}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "3 commits of PR #50 had a failed check since the latest answer; still: PR #50 conflicts with its base" ]
}

@test "a failed read of an earlier page of commits exits non-zero and prints nothing" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{
  "number": 50, "opened": "00:30", "committed": "07:50", "conflicting": true, "checks": {"test": "success"},
  "commits": $(earlier_commits 20 3)
}]}]}
JSON

  GH_FAIL="before=" run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}

# Puts a gh in front of the fake one that answers every commits page query with the output of $1, and passes the rest on.
page_answer() {
  printf '#!/usr/bin/env bash\ncase "$*" in *before=*) %s; exit 0 ;; esac\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' \
    "$1" "${BATS_TEST_DIRNAME}" >"${BATS_TEST_TMPDIR}/bin/gh"
}

@test "an earlier page of commits that comes back empty exits non-zero and prints nothing" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{
  "number": 50, "opened": "00:30", "committed": "07:50", "conflicting": true, "checks": {"test": "success"},
  "commits": $(earlier_commits 20 3)
}]}]}
JSON
  page_answer 'echo null'

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}

@test "an earlier page of commits that does not move back stops the read instead of repeating it" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{
  "number": 50, "opened": "00:30", "committed": "07:50", "conflicting": true, "checks": {"test": "success"},
  "commits": $(earlier_commits 20 3)
}]}]}
JSON
  page_answer 'echo "{\"nodes\":[],\"pageInfo\":{\"hasPreviousPage\":true,\"startCursor\":\"1\"}}"'

  run --separate-stderr perl -e 'alarm 20; exec @ARGV' bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}

@test "an earlier page of commits with no commits exits non-zero even when it says no earlier commits remain" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{
  "number": 50, "opened": "00:30", "committed": "07:50", "conflicting": true, "checks": {"test": "success"},
  "commits": $(earlier_commits 20 3)
}]}]}
JSON
  page_answer 'echo "{\"nodes\":[],\"pageInfo\":{\"hasPreviousPage\":false,\"startCursor\":null}}"'

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}

@test "an earlier commit whose only failed check is the 101st counts as a commit with a failed check" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{
  "number": 50, "opened": "00:30", "committed": "07:50", "conflicting": true, "checks": {"test": "success"},
  "commits": $(earlier_commits 2 2 | jq -c '. + [{sha: "1111111111111111111111111111111111111111", committed: "07:00", checks: ([range(1; 101) | {key: "check-\(.)", value: "success"}] + [{key: "check-101", value: "failure"}] | from_entries)}]')
}]}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "3 commits of PR #50 had a failed check since the latest answer; still: PR #50 conflicts with its base" ]
}

@test "a failed read of a later page of an earlier commit's checks exits non-zero and prints nothing" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{
  "number": 50, "opened": "00:30", "committed": "07:50", "conflicting": true, "checks": {"test": "success"},
  "commits": [{"sha": "1111111111111111111111111111111111111111", "committed": "07:00", "checks": $(checks_150 success)}]
}]}]}
JSON

  GH_FAIL="after=" run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}

# Puts a gh in front of the fake one that answers every checks page query with the output of $1, adding a line to checks-pages for each,
# and passes the rest on.
checks_page_answer() {
  printf '#!/usr/bin/env bash\ncase "$*" in *after=*) echo >>"%s/checks-pages"; %s; exit 0 ;; esac\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' \
    "${BATS_TEST_TMPDIR}" "$1" "${BATS_TEST_DIRNAME}" >"${BATS_TEST_TMPDIR}/bin/gh"
}

@test "a later page of an earlier commit's checks that comes back with no data exits non-zero and prints nothing" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{
  "number": 50, "opened": "00:30", "committed": "07:50", "conflicting": true, "checks": {"test": "success"},
  "commits": [{"sha": "1111111111111111111111111111111111111111", "committed": "07:00", "checks": $(checks_150 failure)}]
}]}]}
JSON
  checks_page_answer 'echo null'

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}

@test "a page of checks that returns its own cursor stops after one page read instead of repeating it" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": $(checks_150 success)}]}]}
JSON
  # The first page of 150 checks ends at the cursor 100, which this page returns again.
  checks_page_answer 'echo "{\"nodes\":[{\"__typename\":\"StatusContext\",\"context\":\"lint\",\"state\":\"SUCCESS\",\"createdAt\":\"2027-01-15T07:20:00Z\"}],\"pageInfo\":{\"hasNextPage\":true,\"endCursor\":\"100\"}}"'

  run --separate-stderr perl -e 'alarm 20; exec @ARGV' bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  [ "$(grep -c '' "${BATS_TEST_TMPDIR}/checks-pages")" = 1 ]
}

@test "a failed check whose name holds a newline and tabs yields one line of five fields and no injected command" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"x\n9; touch pwned\tstart-owner\ty": "failure"}}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  tabs="${lines[0]//[^$'\t']/}"
  [ "${#tabs}" -eq 4 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "a reason holding a single quote reads back unchanged from the start command" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 15, "opened": "07:10", "checks": {"it's": "failure"}}]}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  IFS=$'\t' read -r _ action reason start _ <<<"${lines[0]}"
  [ "${action}" = start-owner ]
  [ "${reason}" != "${reason#*it\'s}" ]
  eval "set -- ${start#bash }"
  [ "$1" = "${oe}" ]
  [ "${*: -1}" = "${reason}" ]
}

# Rows 9 and 10: CI on the head

@test "a running check on the PR head waits for CI" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"lint": "success", "test": "in_progress"}}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-ci ]
}

@test "a PR head pushed five minutes ago with no checks waits for CI, even when committed long before" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "committed": "06:00", "pushed": "07:55"}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-ci ]
}

@test "a PR head with no checks ten minutes after its push is held" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "pushed": "07:40"}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "no checks on bbbbbbb 1200s after its push" ]
}

@test "a check cancelled in one suite and passed by a later run of the same name in another suite counts as passed" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{"number": 50, "opened": "07:10", "check_runs": [
      {"name": "gate", "result": "cancelled", "suite": 1, "workflow": 7, "started": "07:15"},
      {"name": "gate", "result": "success", "suite": 2, "workflow": 7, "started": "07:16"}
    ]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "a check cancelled in one suite while a later run of the same name in another suite is running waits for CI" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{"number": 50, "opened": "07:10", "check_runs": [
      {"name": "gate", "result": "cancelled", "suite": 1, "workflow": 7, "started": "07:15"},
      {"name": "gate", "result": "in_progress", "suite": 2, "workflow": 7, "started": "07:16"}
    ]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-ci ]
}

@test "a cancelled check with no later run of the same name gets an Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{"number": 50, "opened": "07:10", "check_runs": [
      {"name": "gate", "result": "cancelled", "suite": 2, "workflow": 7, "started": "07:16"},
      {"name": "lint", "result": "success", "suite": 1, "started": "07:17"}
    ]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "a check cancelled in one workflow and passed by a later run of the same name from another workflow gets an Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{"number": 50, "opened": "07:10", "check_runs": [
      {"name": "gate", "result": "cancelled", "suite": 1, "workflow": 7, "started": "07:15"},
      {"name": "gate", "result": "success", "suite": 2, "workflow": 8, "started": "07:16"}
    ]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

# Prints 150 checks named check-1 to check-150, which GitHub returns over two pages.
# check-150, on the second page, has the result $1, and every other check passed.
checks_150() {
  jq -nc --arg last "$1" '[range(1; 150) | {key: "check-\(.)", value: "success"}] + [{key: "check-150", value: $last}] | from_entries'
}

@test "a pending check on the second page of a PR head with 150 checks waits for CI" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": $(checks_150 in_progress)}]}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-ci ]
}

@test "a failed check on the second page of a PR head with 150 checks gets an Owner that names it" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": $(checks_150 failure)}]}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
  [ "$(field_of 5 3)" = "checks failed on bbbbbbb: check-150" ]
}

@test "a failed read of the second page of checks exits non-zero and prints nothing" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": $(checks_150 success)}]}]}
JSON

  GH_FAIL="after=" run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}

@test "a failed check on the second page of a 64-digit PR head of a SHA-256 repository gets an Owner that names it" {
  sha256_head="$(printf 'f%.0s' {1..64})"
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "head_sha": "${sha256_head}", "opened": "07:10", "checks": $(checks_150 failure)}]}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
  [ "$(field_of 5 3)" = "checks failed on fffffff: check-150" ]
}

# Rows 8 and 11 to 13: the verdict on the head, and re-run requests

@test "a head that passed its checks with no verdict gets a Verifier with the command that starts it" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
  [ "$(field_of 5 4)" = "bash '${oe}' start verifier o/r 5" ]
}

@test "a 64-digit head of a SHA-256 repository that passed its checks with no verdict gets a Verifier, as a 40-digit head does" {
  sha256_head="$(printf 'f%.0s' {1..64})"
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "head_sha": "${sha256_head}", "opened": "07:10", "checks": {"test": "success"}}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
  [ "$(field_of 5 4)" = "bash '${oe}' start verifier o/r 5" ]
}

@test "a PR head of 63 digits or with uppercase digits is unreadable, so oe ready exits non-zero and prints nothing" {
  digits_63="$(printf 'f%.0s' {1..63})"
  uppercase_64="$(printf 'F%.0s' {1..64})"

  for head in "${digits_63}" "${uppercase_64}"; do
    github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "head_sha": "${head}", "opened": "07:10", "checks": {"test": "success"}}]}]}
JSON

    run --separate-stderr bash "${oe}" ready o/r 1

    [ "${status}" -eq 1 ]
    [ -z "${output}" ]
    [ "${stderr}" = "oe ready: pull request list unreadable" ]
  done
}

@test "pending verify statuses on the head are no verdict, so the head still gets a Verifier" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["pending", "pending", "pending"]}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "a first failure verdict on the head since the latest answer gets an Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:02", "body": "<!-- oe:question -->\nWhich option?"},
      {"by": "OWNER", "at": "07:05", "body": "<!-- oe:answer -->\nA. Keep it"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["failure", "pending"]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
  [ "$(field_of 5 3)" = "failure verdict on bbbbbbb" ]
}

@test "a failure verdict on the head when an earlier commit of the PR had one since the latest answer holds the Issue" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:02", "body": "<!-- oe:question -->\nWhich option?"},
      {"by": "OWNER", "at": "07:05", "body": "<!-- oe:answer -->\nA. Keep it"}
    ],
    "pull_requests": [{
      "number": 50, "opened": "07:10", "committed": "07:40", "pushed": "07:40", "checks": {"test": "success"},
      "verdicts": [{"state": "failure", "at": "07:50"}],
      "commits": [{"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "success"},
        "verdicts": [{"state": "failure", "at": "07:20"}]}]
    }]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "failure verdict on bbbbbbb" ]
}

@test "a failure verdict on an earlier commit committed before the latest answer does not keep the head's first one from getting an Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:25", "body": "<!-- oe:hold -->\nfailure verdict on 1111111"},
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:answer -->\nFix the timeout"}
    ],
    "pull_requests": [{
      "number": 50, "opened": "07:00", "committed": "07:40", "pushed": "07:40", "checks": {"test": "success"},
      "verdicts": [{"state": "failure", "at": "07:50"}],
      "commits": [{"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "success"},
        "verdicts": [{"state": "failure", "at": "07:20"}]}]
    }]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "after a re-run request the older failure verdict counts as none, and a Verifier marker older than the request neither waits nor holds" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": $(marker_body verifier 07:15 "${pr50}"),
    "comments": [
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
      {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": [{"state": "failure", "at": "07:20"}]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "a Verifier started after a re-run request waits for its own verdict instead of taking the older one as its result" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": $(marker_body verifier 07:45 "${pr50}"),
    "comments": [
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
      {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"},
      "verdicts": [{"state": "pending", "at": "07:45"}, {"state": "failure", "at": "07:20"}]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-agent ]
}

@test "a failure verdict newer than a re-run request since the latest answer holds the Issue" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
      {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"},
      "verdicts": [{"state": "failure", "at": "07:50"}, {"state": "pending", "at": "07:45"}, {"state": "failure", "at": "07:20"}]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "failure verdict on bbbbbbb" ]
}

@test "with a cache, a failure verdict that replaces an older one after a re-run request holds the Issue on the next run" {
  export OE_READY_CACHE="${BATS_TEST_TMPDIR}/cache"
  mkdir -p "${OE_READY_CACHE}"
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
      {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": [{"state": "failure", "at": "07:20"}]}]
  }]
}
JSON
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]

  # The run in between never saw the new Verifier's pending status, so only the time of the newest verdict changed.
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
      {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"},
      "verdicts": [{"state": "failure", "at": "07:50"}, {"state": "pending", "at": "07:45"}, {"state": "failure", "at": "07:20"}]}]
  }]
}
JSON
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "failure verdict on bbbbbbb" ]
}

@test "a re-run request followed by a failed check on the head gets an Owner, not a Verifier" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
      {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "failure"}, "verdicts": [{"state": "failure", "at": "07:20"}]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
  [ "$(field_of 5 3)" = "checks failed on bbbbbbb: test" ]
}

@test "a re-run request does not reset the cap of 3 commits with a failed check" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:45", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
      {"by": "OWNER", "at": "07:50", "body": "<!-- oe:rerun -->\nJudge it again"}
    ],
    "pull_requests": [{
      "number": 50, "opened": "07:00", "committed": "07:40", "checks": {"test": "failure"},
      "commits": [
        {"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "failure"}},
        {"sha": "3333333333333333333333333333333333333333", "committed": "07:30", "checks": {"lint": "failure"}}
      ]
    }]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "3 commits of PR #50 had a failed check since the latest answer; still: checks failed on bbbbbbb: test" ]
}

@test "a re-run request from an untrusted author is no record, so the failure verdict still holds the Issue on its hold" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
      {"by": "NONE", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": [{"state": "failure", "at": "07:20"}]}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]
}

@test "a re-run request after an answer whose Owner pushed nothing replaces the answer, so the head gets a Verifier" {
  github <<JSON
{
  "issues": [{
    "number": 5,
    "branch": true,
    "body": $(marker_body owner 07:32 "" id),
    "comments": [
      {"by": "OWNER", "at": "07:25", "body": "<!-- oe:hold -->\nWhich option?"},
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:answer -->\nA. Keep it"},
      $(end_record 07:40),
      {"by": "OWNER", "at": "07:45", "body": "<!-- oe:hold -->\npr-owner started at 2027-01-15T07:32:00Z, ended at 2027-01-15T07:40:00Z, and gave no result"},
      {"by": "OWNER", "at": "07:50", "body": "<!-- oe:rerun -->\nJudge it again"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "an answer newer than the re-run request since the head's push gets an Owner" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "comments": [
      {"by": "OWNER", "at": "07:25", "body": "<!-- oe:hold -->\nWhich option?"},
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:rerun -->\nJudge it again"},
      {"by": "OWNER", "at": "07:35", "body": "<!-- oe:answer -->\nA. Keep it"}
    ],
    "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
  }]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
  [ "$(field_of 5 3)" = "an answer since the head's push" ]
}

@test "a success verdict on the head waits for the merge" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success", "pending"]}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "a success verdict on a PR still a draft holds the Issue, and on a PR ready for review waits for the merge" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "draft": true, "checks": {"test": "success"}, "verdicts": ["success"]}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]
  [ "$(field_of 5 3)" = "success verdict on bbbbbbb, but PR #50 is still a draft" ]

  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "draft": false, "checks": {"test": "success"}, "verdicts": ["success"]}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "with a cache, a draft the person marked ready for review waits for the merge at the next run" {
  export OE_READY_CACHE="${BATS_TEST_TMPDIR}/cache"
  mkdir -p "${OE_READY_CACHE}"
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "draft": true, "checks": {"test": "success"}, "verdicts": ["success"]}]}]}
JSON
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = hold ]

  # The fake moves no update time on a change of draft state, so only the draft state of the pull request changed.
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "draft": false, "checks": {"test": "success"}, "verdicts": ["success"]}]}]}
JSON
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "with skills.oe.markReady set to false, a success verdict on a draft waits for the merge" {
  git config --global skills.oe.markReady false
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "draft": true, "checks": {"test": "success"}, "verdicts": ["success"]}]}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "with a cache, a change of skills.oe.markReady changes the action of a draft with a success verdict at the next run" {
  export OE_READY_CACHE="${BATS_TEST_TMPDIR}/cache"
  mkdir -p "${OE_READY_CACHE}"
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "draft": true, "checks": {"test": "success"}, "verdicts": ["success"]}]}]}
JSON
  run bash "${oe}" ready o/r 1
  [ "$(action_of 5)" = hold ]

  git config --global skills.oe.markReady false
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]
}

@test "a head that lacks a merged sibling PR is verified, since the engineer updates the branch" {
  github <<'JSON'
{
  "issues": [
    {"number": 4, "closed": true, "pull_requests": [{"number": 40, "state": "merged", "opened": "07:05", "merged": "07:30"}]},
    {"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "missing_merges": [40]}]}
  ]
}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

# A cached line and the checks on the head

# Prints, as JSON, Issue 5 with an open PR whose head holds a cancelled run of gate that a later run replaced,
# the further check runs $1, and the oe/verify states $2, none by default.
replaced_cancel_head() {
  cat <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "verdicts": ${2:-[]}, "check_runs": [
  {"name": "gate", "result": "cancelled", "suite": 1, "workflow": 7, "started": "07:15"},
  {"name": "gate", "result": "success", "suite": 2, "workflow": 7, "started": "07:16"},
  $1
]}]}]}
JSON
}

# Prints, as JSON, the check run of $1 with the result $2 in the check suite $3, started at $4, HH:MM.
run_of() {
  printf '{"name": "%s", "result": "%s", "suite": %s, "workflow": 7, "started": "%s"}' "$1" "$2" "$3" "$4"
}

# Prints, as JSON, Issue 5 with an open PR whose head holds the checks $1.
head_with_checks() {
  printf '{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": %s}]}]}' "$1"
}

# Prints, as JSON, Issue 5 whose head failed verification, then got a hold and a re-run request, with the check result $1.
rerun_requested_head() {
  cat <<JSON
{"issues": [{"number": 5, "branch": true,
  "comments": [
    {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
    {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
  ],
  "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "$1"}, "verdicts": [{"state": "failure", "at": "07:20"}]}]
}]}
JSON
}

@test "with a cache and a replaced cancelled run on the head, a running check that passes starts a Verifier at the next run" {
  replaced_cancel_head "$(run_of test in_progress 3 07:17)" | github
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-ci ]

  replaced_cancel_head "$(run_of test success 3 07:17)" | github
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "with a cache, a replaced cancelled run, and a success verdict, a check run again that fails starts an Owner at the next run" {
  replaced_cancel_head "$(run_of test success 3 07:17)" '["success"]' | github
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-merge ]

  replaced_cancel_head "$(run_of test failure 4 07:50)" '["success"]' | github
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "with a cache and a replaced cancelled run on the head, a failed check run again that passes starts a Verifier at the next run" {
  replaced_cancel_head "$(run_of test failure 3 07:17)" | github
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]

  replaced_cancel_head "$(run_of test success 4 07:50)" | github
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "with a cache, a failure verdict, and a re-run request, a running check that passes starts a Verifier at the next run" {
  rerun_requested_head in_progress | github
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-ci ]

  rerun_requested_head success | github
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "with a cache and a replaced cancelled run on the head, a check cancelled while another runs again starts an Owner at the next run" {
  replaced_cancel_head "$(run_of lint success 3 07:17)" | github
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]

  replaced_cancel_head "$(run_of gate success 4 07:50),$(run_of lint cancelled 5 07:50)" | github
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-owner ]
}

@test "with a cache, a check that starts between the reads and passes before the next run leaves no wait for CI" {
  head_with_checks '{"test": "success"}' | github
  head_with_checks '{"test": "success", "lint": "in_progress"}' >"${BATS_TEST_TMPDIR}/at-issue-read.json"
  OE_GITHUB_AT_ISSUE_READ="${BATS_TEST_TMPDIR}/at-issue-read.json" run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-ci ]

  head_with_checks '{"test": "success", "lint": "success"}' | github
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "with a cache, a check that passes between the reads while another runs at the next run is waited for" {
  head_with_checks '{"test": "in_progress"}' | github
  head_with_checks '{"test": "success"}' >"${BATS_TEST_TMPDIR}/at-issue-read.json"
  OE_GITHUB_AT_ISSUE_READ="${BATS_TEST_TMPDIR}/at-issue-read.json" run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]

  head_with_checks '{"test": "success", "lint": "in_progress"}' | github
  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-ci ]
}

# A PR that moved during the read, and reads GitHub cuts short

@test "a push during the read leaves only its Issue to be read again" {
  github <<'JSON'
{
  "issues": [
    {"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "pushed_during_read": true}]},
    {"number": 6}
  ]
}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = read-again ]
  [ -z "$(field_of 5 4)" ]
  [ "$(action_of 6)" = start-owner ]
}

@test "more review threads than one read holds exit 3, which no retry changes, instead of missing engineer input" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"], "older_threads": 100}]}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  case "${stderr}" in
  *"PR #50 has more review threads than one read holds"*) ;;
  *) return 1 ;;
  esac
}

@test "an open PR whose head the read shows as missing exits 1, which a retry can clear, and prints nothing" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "no_head_ref": true}]}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  case "${stderr}" in
  *"PR #50 head unreadable"*) ;;
  *) return 1 ;;
  esac
}

@test "a check of a type oe does not know on the PR head exits 3, which no retry changes" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{"number": 50, "opened": "07:10", "check_runs": [
      {"name": "gate", "result": "success", "suite": 2, "started": "07:16", "type": "FutureCheck"}
    ]}]
  }]
}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  case "${stderr}" in
  *"unknown check type FutureCheck"*) ;;
  *) return 1 ;;
  esac
}

@test "older PRs left out of the read do not fail it, and the newest one decides the action" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 15, "opened": "07:10", "checks": {"test": "success"}}], "older_pull_requests": 100}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = start-verifier ]
}

@test "--running, which no caller passes any more, is refused as an unknown argument" {
  github <<'JSON'
{"issues": [{"number": 5}, {"number": 6}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1 --running 6

  [ "${status}" -eq 2 ]
  [ -z "${output}" ]
}

@test "--facts, whose only reader is gone, is refused as an unknown argument" {
  github <<'JSON'
{"issues": [{"number": 5}]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1 --facts

  [ "${status}" -eq 2 ]
  [ -z "${output}" ]
}
# Reads of one Issue each

@test "a closed Issue is done without a read of its own, while an open Issue beside it is read" {
  github <<'JSON'
{"issues": [{"number": 5, "closed": true}, {"number": 6}]}
JSON

  run bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  [ "$(action_of 5)" = "done" ]
  [ "$(field_of 5 3)" = closed ]
  [ "$(cat "${OE_GITHUB}.issue-reads")" = 6 ]
}
