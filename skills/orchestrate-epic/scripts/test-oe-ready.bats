#!/usr/bin/env bats
# Tests for oe ready, in two layers.
#
# - The rules: testdata/ready-decisions.jq holds one case for each state the rules in oe-ready.jq tell apart, and one jq start decides them all.
#   Add a case there for anything a GitHub response alone decides.
# - The script: the other tests run oe ready whole, for what only that shows, which is its arguments, exit codes, reads, pages, cache, and printed commands.
#   Each writes the GitHub state it needs as JSON, and testdata/path/gh stands in for gh, and testdata/fake-gh.sh answers every read from that state.
#   One run shows as many facts as fit one state, because a run starts dozens of processes.
# - testdata/fake-github.jq lists every field of the state and its default.
# - Every test runs at 08:00 on the same day, so a working marker started at 02:00 or earlier has expired.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  bats_require_minimum_version 1.5.0
  # oe ready keeps its cache here, so the cache never outlives a test.
  export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache"
  export OE_STATE_DIR="${BATS_TEST_TMPDIR}/state"
  oe="${BATS_TEST_DIRNAME}/oe"
  export PATH="${BATS_TEST_DIRNAME}/testdata/path:${PATH}"
  export OE_GITHUB="${BATS_TEST_TMPDIR}/github.json"
  # A person's own git config never changes what oe ready reads, such as skills.oe.markReady.
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  unset OE_WORKTREE_ROOT
  # Outside any clone, so no line reaches the version log of the clone the suite runs from.
  cd "${BATS_TEST_TMPDIR}" || return 1
  # 2027-01-15 08:00 UTC
  export OE_NOW=1800000000
  # The commit of PR 50 that a Verifier judged before the head moved past it.
  judged=1111111111111111111111111111111111111111
}

# Saves the GitHub state from stdin.
github() {
  cat >"${OE_GITHUB}"
}

# Prints the action that oe ready gave the Issue numbered $1.
action_of() {
  field_of "$1" 2
}

# Prints the field $2 of the line for the Issue numbered $1, counting the Issue number as field 1.
field_of() {
  printf '%s\n' "${lines[@]}" | awk -F '\t' -v n="$1" -v f="$2" '$1 == n { print $f }'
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

# Prints $1 checks named check-1, check-2, and so on, which GitHub returns 100 to a page.
# The last one has the result $2, and every other check passed.
numbered_checks() {
  jq -nc --argjson count "$1" --arg last "$2" '[range(1; $count) | {key: "check-\(.)", value: "success"}] + [{key: "check-\($count)", value: $last}] | from_entries'
}

# Prints, as a JSON array, a hold followed by 120 comments, so the hold is older than the last 100, which one read holds.
old_hold() {
  jq -nc '[{by: "OWNER", at: "07:00", body: "<!-- oe:hold -->\nWhich option should it take?"}] + [range(120) | {by: "NONE", at: "07:10", body: "Any news?"}]'
}

# Prints, as JSON, the Issue numbered $1, whose action takes every kind of read: older comments, earlier commits, later checks, and the
# statuses of the commit that its Verifier marker names, which the head moved past.
every_read() {
  cat <<JSON
{"number": $1, "branch": true,
  "body": "<!-- oe:working role=verifier at=2027-01-15T07:30:00Z sha=${judged} session=s1 -->",
  "comments": $(jq -nc '[range(120) | {by: "NONE", at: "07:10", body: "Any news?"}]'),
  "pull_requests": [{"number": ${1}0, "opened": "00:30", "committed": "07:40", "pushed": "07:40", "checks": $(numbered_checks 150 success),
    "commits": $(earlier_commits 20 0 | jq -c --arg sha "${judged}" '. + [{sha: $sha, committed: "07:20", checks: {test: "success"}, verdicts: [{state: "success", at: "07:35"}]}]')}]}
JSON
}

# Fails unless the last run failed as a read that a retry can clear does: exit 1 and no line.
read_failed() {
  [ "${status}" -eq 1 ] && [ -z "${output}" ]
}

# shellcheck disable=SC2016 # The $ names in the printf formats are jq's.
# Prints the jq program that decides every case of testdata/ready-decisions.jq.
# The rules and the fake are wrapped as they are, so a case runs the text oe ready runs, and only the reads between them are the test's own.
decision_program() {
  # shellcheck source=skills/orchestrate-epic/scripts/oe-config.sh
  source "${BATS_TEST_DIRNAME}/oe-config.sh"
  filter_of() { printf '%s' "${*: -1}"; }
  marker_jq_prelude "${OE_NOW}"
  printf 'def no_checks_grace: %s; def repair_cap: %s; def verify_context: "%s"; def branch_prefix: "%s"; def permanent: "[permanent] ";\n' \
    "${no_checks_grace}" "${repair_cap}" "${verify_context}" "${branch_prefix}"
  local entry
  for entry in "epic epic_lines" "decide classify"; do
    printf 'def %s($settings): def oe_bot: $settings.bot; def mark_ready: $settings.mark_ready;\n' "${entry% *}"
    printf 'def pr_heads: $settings.pr_heads; def marker_heads: $settings.marker_heads;\n'
    cat "${BATS_TEST_DIRNAME}"/{oe-records,oe-marker,oe-facts,oe-ready}.jq
    printf '%s;\n' "${entry#* }"
  done
  # The Issue read selects every page of its checks and commits, and the state of its head's checks, which fake-gh.sh finds out from the query.
  printf 'def fake_github($state; $call; $arg): true as $commit_pages | true as $head_state |\n%s;\n' "$(<"${BATS_TEST_DIRNAME}/testdata/fake-github.jq")"
  printf 'def verdict_lines: %s;\n' "$(verify_statuses filter_of o/r sha)"
  printf 'def pushed_epoch($sha): %s;\n' "$(pushed_at filter_of o/r branch '\($sha)')"
  cat "${BATS_TEST_DIRNAME}/testdata/ready-decisions.jq"
}

@test "the rules give every GitHub state of ready-decisions.jq its action" {
  decision_program >"${BATS_TEST_TMPDIR}/decisions.jq"

  run jq -nr -f "${BATS_TEST_TMPDIR}/decisions.jq"

  echo "${output}"
  echo "# ${lines[${#lines[@]} - 1]}" >&3
  [ "${status}" -eq 0 ]
  [[ "${output}" =~ ^[1-9][0-9]*\ cases,\ 0\ differ$ ]]
}

@test "an argument or a setting it cannot use exits 2 and prints no line" {
  github <<<'{"issues": [{"number": 5}, {"number": 6}]}'

  OE_NOW='1 + 1' run --separate-stderr bash "${oe}" ready o/r 1
  [ "${status}" -eq 2 ]
  [ "${stderr_lines[0]}" = 'OE_NOW must be epoch seconds' ]

  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=skills.bot GIT_CONFIG_VALUE_0='bad"login' run --separate-stderr bash "${oe}" ready o/r 1
  [ "${status}" -eq 2 ]
  [ -z "${output}" ]
  [ "${stderr}" != "${stderr#*skills.bot}" ]

  # Two arguments that oe ready took once.
  for argument in "--running 6" --facts; do
    # shellcheck disable=SC2086 # The option and its value are two arguments.
    run --separate-stderr bash "${oe}" ready o/r 1 ${argument}
    echo "${argument}: ${status} ${output}"
    [ "${status}" -eq 2 ]
    [ -z "${output}" ]
  done
}

@test "one line for each Issue in number order: its action, reason, command, and title" {
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=skills.bot GIT_CONFIG_VALUE_0=agent-app
  # oe ready reads GitHub only, so a state directory it cannot read does not matter.
  mkdir -p "${OE_STATE_DIR}"
  chmod 000 "${OE_STATE_DIR}"
  github <<'JSON'
{
  "other_open_pull_requests": 150,
  "issues": [
    {"number": 13, "title": "Fork", "branch": true, "pull_requests": [{"number": 130, "opened": "07:10", "from_fork": true}]},
    {"number": 5, "title": "Add the login form", "blocked_by": [{"number": 3, "state": "completed"}]},
    {"number": 6, "title": "Remove the old route", "closed": true, "branch": true, "older_comments": 150},
    {"number": 7, "title": "Rename\tthe\r\nkey", "blocked_by": [{"number": 3, "state": "open"}]},
    {"number": 8, "branch": true, "pull_requests": [{"number": 80, "state": "closed", "opened": "07:10"}]},
    {"number": 9, "branch": true, "pull_requests": [{"number": 90, "opened": "07:10", "checks": {"test": "success"}}]},
    {"number": 10, "branch": true, "comments": [
      {"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?\n- A"}]},
    {"number": 11, "branch": true, "pull_requests": [{"number": 110, "opened": "07:10", "checks": {"it's": "failure"}}]},
    {"number": 12, "branch": true, "pull_requests": [{"number": 120, "opened": "07:10", "checks": {"x\n9; touch pwned\tstart-owner\ty": "failure"}}]},
    {"number": 14, "branch": true, "pull_requests": [{"number": 140, "opened": "07:10", "checks": {"test": "success"}, "pushed_during_read": true}]},
    {"number": 15, "branch": true, "pull_requests": [{"number": 150, "opened": "00:30", "pushed": "07:55"}]}
  ]
}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1
  chmod 755 "${OE_STATE_DIR}"

  [ "${status}" -eq 0 ]
  [ "$(printf '%s\n' "${lines[@]}" | cut -f1 | tr '\n' ' ')" = "5 6 7 8 9 10 11 12 13 14 15 " ]
  [ "$(printf '%s\n' "${lines[@]}" | awk -F '\t' '{ print NF }' | sort -u)" = 5 ]
  [ "${lines[0]}" = $'5\tstart-owner\tno PR yet\tbash \''"${oe}"$'\' start owner o/r 5 \'no PR yet\'\tAdd the login form' ]
  [ "${lines[1]}" = $'6\tdone\tclosed\t\tRemove the old route' ]
  [ "${lines[2]}" = $'7\twait-dependencies\t#3 open\t\tRename the  key' ]
  [ "$(field_of 8 4)" = "bash '${oe}' hold o/r 8 'PR #80 was closed without merging' pr-closed" ]
  [ "$(field_of 9 4)" = "bash '${oe}' start verifier o/r 9" ]
  [ "$(field_of 10 3)" = 'question https://github.com/o/r/issues/10#issuecomment-1 has no answer yet:\nWhich option?\n- A' ]
  [ "$(field_of 10 4)" = "bash '${oe}' question o/r 10 --answer <reply>" ]
  [ "$(action_of 12)" = start-owner ]
  # A push during the read leaves only its Issue to be read again.
  [ "$(action_of 14)" = read-again ]
  [ -z "$(field_of 14 4)" ]
  # A commit made hours ago and pushed five minutes ago waits for its first check, so the push time reaches the rules.
  [ "$(action_of 15)" = wait-ci ]

  # The quoted reason reads back unchanged from the command.
  reason="$(field_of 11 3)"
  [ "${reason}" = "checks failed on bbbbbbb: it's" ]
  command="$(field_of 11 4)"
  eval "set -- ${command#bash }"
  [ "$1" = "${oe}" ]
  [ "${*: -1}" = "${reason}" ]

  # A closed Issue gets no read of its own, a fork's head is no Issue's, and no read lists every open pull request.
  [ "$(sort -n "${OE_GITHUB}.issue-reads" | tr '\n' ' ')" = "5 7 8 9 10 11 12 13 14 15 " ]
  [ "$(action_of 13)" = start-owner ]
  run -1 grep -E '^(pulls |head 130$|statuses b*130$)' "${OE_GITHUB}.calls"
}

@test "comments, commits, and checks past the first page decide the action" {
  github <<JSON
{"issues": [
  {"number": 5, "comments": $(old_hold)},
  {"number": 6, "branch": true, "comments": $(old_hold), "pull_requests": [{"number": 60, "opened": "07:05"}]},
  {"number": 7, "branch": true, "pull_requests": [{"number": 70, "opened": "00:30", "committed": "07:50", "conflicting": true,
    "checks": {"test": "success"}, "commits": $(earlier_commits 20 3)}]},
  {"number": 8, "branch": true, "pull_requests": [{"number": 80, "opened": "00:30", "committed": "07:50", "conflicting": true,
    "checks": {"test": "success"}, "commits": $(earlier_commits 70 3)}]},
  {"number": 9, "branch": true, "pull_requests": [{"number": 90, "opened": "00:30", "committed": "07:50", "conflicting": true,
    "checks": {"test": "success"},
    "commits": $(earlier_commits 2 2 | jq -c --argjson checks "$(numbered_checks 101 failure)" '. + [{sha: ("2" * 40), committed: "07:00", checks: $checks}]')}]},
  {"number": 10, "branch": true, "pull_requests": [{"number": 100, "opened": "07:10", "checks": $(numbered_checks 150 in_progress)}]},
  {"number": 11, "branch": true, "pull_requests": [{"number": 110, "head_sha": "$(printf 'f%.0s' {1..64})", "opened": "07:10",
    "checks": $(numbered_checks 150 failure)}]},
  $(every_read 12)
]}
JSON

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]
  [ "$(action_of 6)" = wait-answer ]
  for n in 7 8 9; do
    echo "Issue ${n}: $(field_of "${n}" 3)"
    [ "$(action_of "${n}")" = hold ]
    [ "$(field_of "${n}" 3)" = "3 commits of PR #${n}0 had a failed check since the latest answer; still: PR #${n}0 conflicts with its base" ]
  done
  [ "$(action_of 10)" = wait-ci ]
  [ "$(action_of 11)" = start-owner ]
  [ "$(field_of 11 3)" = "checks failed on fffffff: check-150" ]
  [ "$(action_of 12)" = start-verifier ]
}

@test "a read that never returns fails within the read limit, exits 1, and prints nothing" {
  github <<<"{\"issues\": [$(every_read 5)]}"
  read_limit=1
  # The runs share the machine, and a hanging read takes 30 seconds.
  seconds_for_the_other_reads=14

  # In the order oe ready makes them, the last one for the commit that the marker names. The runs mostly wait, so they wait at the same time.
  reads=(subIssues IssueBranches /statuses /activity num=5 issues/5/comments before= after= "commits/${judged}/statuses")
  for i in "${!reads[@]}"; do
    (
      code=0
      started="$(date +%s)"
      GH_HANG="${reads[i]}" OE_READ_TIMEOUT="${read_limit}" XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache${i}" \
        bash "${oe}" ready o/r 1 >"${i}.out" 2>/dev/null || code=$?
      echo "${code} $(($(date +%s) - started))" >"${i}.end"
    ) 3>&- &
  done
  wait

  for i in "${!reads[@]}"; do
    read -r code seconds <"${i}.end"
    echo "${reads[i]}: exit ${code} after ${seconds} s"
    [ "${code}" -eq 1 ]
    [ ! -s "${i}.out" ]
    [ "${seconds}" -le "$((read_limit + seconds_for_the_other_reads))" ]
  done
}

@test "a read cut short exits 1 and prints nothing instead of deciding on a part" {
  github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "00:30", "committed": "07:50",
  "checks": $(numbered_checks 150 success), "commits": $(earlier_commits 20 0)}]}]}
JSON
  # The Issue read that holds nothing, then earlier commits and later checks: no data, a page that does not move on, and an empty page.
  while IFS='|' read -r read answer; do
    rm -rf "${XDG_CACHE_HOME}" "${OE_GITHUB}.answered"
    GH_ANSWER_TO="${read}" GH_ANSWER="${answer}" run --separate-stderr perl -e 'alarm 20; exec @ARGV' bash "${oe}" ready o/r 1
    echo "${read} answered ${answer}: ${status} ${output}"
    read_failed
    [ "$(grep -c '' "${OE_GITHUB}.answered")" -eq 1 ]
    [ -z "$(find "${XDG_CACHE_HOME}" -type f 2>/dev/null)" ]
  done <<'ANSWERS'
num=5|
before=|null
before=|{"nodes":[],"pageInfo":{"hasPreviousPage":true,"startCursor":"1"}}
before=|{"nodes":[],"pageInfo":{"hasPreviousPage":false,"startCursor":null}}
after=|null
after=|{"nodes":[{"__typename":"StatusContext","context":"lint","state":"SUCCESS","createdAt":"2027-01-15T07:20:00Z"}],"pageInfo":{"hasNextPage":true,"endCursor":"100"}}
ANSWERS

  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "comments": [{"by": "OWNER", "at": "07:20", "body": "<!-- oe:question -->\nWhich option?"}], "older_comments": 150}]}
JSON
  run --separate-stderr bash "${oe}" ready o/r 1
  read_failed
  [ "${stderr}" != "${stderr#*holds fewer than its 151 comments}" ]
}

@test "a PR head of 63 digits or with uppercase digits is unreadable, so it exits 1 and prints nothing" {
  for head in "$(printf 'f%.0s' {1..63})" "$(printf 'F%.0s' {1..64})"; do
    github <<JSON
{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "head_sha": "${head}", "opened": "07:10", "checks": {"test": "success"}}]}]}
JSON
    run --separate-stderr bash "${oe}" ready o/r 1
    echo "${head}: ${status} ${output}"
    read_failed
    [ "${stderr}" = "oe ready: pull request list unreadable" ]
  done
}

@test "a state that no retry reads differently exits 3 and prints nothing, from the Epic read and from an Issue read" {
  github <<<'{"older_children": 1, "issues": [{"number": 5}]}'
  run --separate-stderr bash "${oe}" ready o/r 1
  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  [ "${stderr}" != "${stderr#*more than 1 child Issues}" ]

  github <<<'{"issues": [{"number": 5, "blocked_by": [{"number": 7, "state": "completed"}], "older_blocked_by": 100}]}'
  run --separate-stderr bash "${oe}" ready o/r 1
  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  [ "${stderr}" != "${stderr#*Issue #5 has more dependencies than one read holds}" ]
}

@test "a question by a bot this clone does not name stops the run with exit 3, whether skills.bot is unset or unreadable, and shows once it is set" {
  github <<'JSON'
{"issues": [{"number": 4}, {"number": 5, "comments": [{"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"}]}]}
JSON
  git init -q clone
  cd clone

  run --separate-stderr bash "${oe}" ready o/r 1
  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  [ "${stderr}" != "${stderr#*Bot agent-app*skills.bot}" ]

  # The line a clone that names the bot cached is not reused once the config cannot be read.
  git config skills.bot agent-app
  run --separate-stderr bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 5)" = wait-answer ]

  echo '[broken' >>.git/config
  run --separate-stderr bash "${oe}" ready o/r 1
  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
}

# Writes GitHub for the cache test, with $1 as the title of Issue 5, $2 as the draft state of Issue 6's PR, the verdicts $3 on the commit
# that Issue 7's Verifier marker names, which the head moved past, and the verdicts $4 on the head of Issue 8.
cached_github() {
  github <<JSON
{"issues": [
  {"number": 5, "title": "$1", "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "in_progress"}}]},
  {"number": 6, "branch": true, "pull_requests": [{"number": 60, "opened": "07:10", "draft": $2, "checks": {"test": "success"}, "verdicts": ["success"]}]},
  {"number": 7, "branch": true, "body": "<!-- oe:working role=verifier at=2027-01-15T07:30:00Z sha=${judged} session=s1 -->",
    "pull_requests": [{"number": 70, "opened": "07:10", "committed": "07:40", "pushed": "07:40", "checks": {"test": "success"},
      "commits": [{"sha": "${judged}", "committed": "07:20", "checks": {"test": "success"}, "verdicts": $3}]}]},
  {"number": 8, "branch": true, "comments": [
      {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
      {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}],
    "pull_requests": [{"number": 80, "opened": "07:10", "checks": {"test": "success"}, "verdicts": $4}]},
  {"number": 9, "branch": true, "pull_requests": [{"number": 90, "opened": "07:10", "draft": true, "checks": {"test": "success"}, "verdicts": ["success"]}]}
]}
JSON
}

@test "with a cache, only an Issue that changed is read again, and every change shows at the next run" {
  export OE_READY_CACHE="${BATS_TEST_TMPDIR}/ready-cache"
  cached_github "Old title" true '[]' '[{"state": "failure", "at": "07:20"}]'
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(printf '%s\n' "${lines[@]}" | cut -f2 | tr '\n' ' ')" = "wait-ci hold wait-agent start-verifier hold " ]
  [ "$(field_of 5 5)" = "Old title" ]

  # Nothing moves an update time: a title, a draft state, a verdict on a commit that is no longer the head, and a failure verdict in place
  # of an older one, whose pending status no run saw.
  rm "${OE_GITHUB}.issue-reads"
  cached_github "New title" false '[{"state": "success", "at": "07:50"}]' \
    '[{"state": "failure", "at": "07:50"}, {"state": "pending", "at": "07:45"}, {"state": "failure", "at": "07:20"}]'
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(printf '%s\n' "${lines[@]}" | cut -f2 | tr '\n' ' ')" = "wait-ci wait-merge start-verifier hold hold " ]
  [ "$(field_of 5 5)" = "New title" ]
  [ "$(field_of 8 3)" = "failure verdict on bbbbbbb" ]
  [ "$(tr '\n' ' ' <"${OE_GITHUB}.issue-reads")" = "6 7 8 " ]

  # A failed read, here with an HTTP error, does not fall back on the cache.
  GH_FAIL=IssueBranches run --separate-stderr bash "${oe}" ready o/r 1
  read_failed

  github <<<"$(jq '.issues |= map(select(.number == 9))' "${OE_GITHUB}")"
  git config --global skills.oe.markReady false
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(action_of 9)" = wait-merge ]
}

# Prints, as JSON, the Issue numbered $1, whose head holds a cancelled run of gate that a later run replaced, the check runs $2,
# and the oe/verify states $3, none by default. The cancelled run keeps the state of the head's checks a failure, whatever the others do.
replaced_cancel() {
  printf '{"number": %s, "branch": true, "pull_requests": [{"number": %s0, "opened": "07:10", "verdicts": %s, "check_runs": [' "$1" "$1" "${3:-[]}"
  printf '%s, %s, %s]}]}' "$(run_of gate cancelled 1 07:15)" "$(run_of gate success 2 07:16)" "$2"
}

# Prints, as JSON, the check run of $1 with the result $2 in the check suite $3, started at $4, HH:MM.
run_of() {
  printf '{"name": "%s", "result": "%s", "suite": %s, "workflow": 7, "started": "%s"}' "$1" "$2" "$3" "$4"
}

# Prints, as JSON, the Issue numbered $1, whose head holds the checks $2.
head_with_checks() {
  printf '{"number": %s, "branch": true, "pull_requests": [{"number": %s0, "opened": "07:10", "checks": %s}]}' "$1" "$1" "$2"
}

# Prints, as JSON, the Issue numbered $1, whose head failed verification and then got a hold and a re-run request, with the check result $2.
rerun_requested() {
  cat <<JSON
{"number": $1, "branch": true, "comments": [
    {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
    {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}],
  "pull_requests": [{"number": ${1}0, "opened": "07:10", "checks": {"test": "$2"}, "verdicts": [{"state": "failure", "at": "07:20"}]}]}
JSON
}

@test "with a cache, a check that changes while the state of the head's checks stays a failure shows at the next run" {
  github <<JSON
{"issues": [
  $(replaced_cancel 5 "$(run_of test in_progress 3 07:17)"),
  $(replaced_cancel 6 "$(run_of test success 3 07:17)" '["success"]'),
  $(replaced_cancel 7 "$(run_of test failure 3 07:17)"),
  $(rerun_requested 8 in_progress),
  $(replaced_cancel 9 "$(run_of lint success 3 07:17)")
]}
JSON
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(printf '%s\n' "${lines[@]}" | cut -f2 | tr '\n' ' ')" = "wait-ci wait-merge start-owner wait-ci start-verifier " ]

  # Issue 9's gate runs again and passes while its lint is cancelled, so one failure takes the place of another.
  github <<JSON
{"issues": [
  $(replaced_cancel 5 "$(run_of test success 3 07:17)"),
  $(replaced_cancel 6 "$(run_of test failure 4 07:50)" '["success"]'),
  $(replaced_cancel 7 "$(run_of test success 4 07:50)"),
  $(rerun_requested 8 success),
  $(replaced_cancel 9 "$(run_of gate success 4 07:50), $(run_of lint cancelled 5 07:50)")
]}
JSON
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(printf '%s\n' "${lines[@]}" | cut -f2 | tr '\n' ' ')" = "start-verifier start-owner start-verifier start-verifier start-owner " ]
}

@test "with a cache, an action decided on checks that changed between the reads of one run does not stay" {
  export OE_GITHUB_AT_ISSUE_READ="${BATS_TEST_TMPDIR}/at-issue-read.json"
  # The checks at the first run's light read, at its Issue read, and at the second run, and the action of each run.
  while IFS='|' read -r light issue later first second; do
    rm -rf "${XDG_CACHE_HOME}"
    github <<<"{\"issues\": [$(head_with_checks 5 "${light}")]}"
    echo "{\"issues\": [$(head_with_checks 5 "${issue}")]}" >"${OE_GITHUB_AT_ISSUE_READ}"
    run bash "${oe}" ready o/r 1
    [ "$(action_of 5)" = "${first}" ]

    github <<<"{\"issues\": [$(head_with_checks 5 "${later}")]}"
    run bash "${oe}" ready o/r 1
    echo "${light} then ${issue} then ${later}: ${output}"
    [ "$(action_of 5)" = "${second}" ]
  done <<'READS'
{"test": "success"}|{"test": "success", "lint": "in_progress"}|{"test": "success", "lint": "success"}|wait-ci|start-verifier
{"test": "in_progress"}|{"test": "success"}|{"test": "success", "lint": "in_progress"}|start-verifier|wait-ci
READS
}

@test "a shared cache override keeps each repository and Epic's actions separate" {
  export OE_READY_CACHE="${BATS_TEST_TMPDIR}/shared"
  working='{"issues": [{"number": 5, "body": "<!-- oe:working role=owner at=2027-01-15T07:30:00Z session=s1 -->"}]}'
  github <<<"${working}"
  run bash "${oe}" ready o/r 1
  [ "$(action_of 5)" = wait-agent ]

  github <<<'{"issues": [{"number": 5}]}'
  run bash "${oe}" ready o/other 1
  [ "$(action_of 5)" = start-owner ]

  github <<<"${working}"
  run bash "${oe}" ready o/other 2
  [ "$(action_of 5)" = wait-agent ]
}
