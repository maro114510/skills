#!/usr/bin/env bats
# Tests for oe wait.
#
# - oe wait sees GitHub only as the output of oe ready, so most tests run it beside testdata/fake-ready.sh, which gives it the runs that OE_RUNS lists.
# - testdata/clock holds a clock that its own sleep moves, so no test waits for real, and a test reads how long each pause was.
# - The last tests run the real oe ready on a state that testdata/fake-gh.sh answers from, to show which Issues it reads again.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  bats_require_minimum_version 1.5.0
  oe="${BATS_TEST_DIRNAME}/oe"
  scripts="${BATS_TEST_DIRNAME}"
  cd "${BATS_TEST_TMPDIR}" || return 1
  mkdir scripts
  ln -s "${BATS_TEST_DIRNAME}/oe-wait.sh" "${BATS_TEST_DIRNAME}/oe-config.sh" scripts/
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-ready.sh" scripts/oe-ready.sh
  export PATH="${BATS_TEST_DIRNAME}/testdata/clock:${BATS_TEST_DIRNAME}/testdata/path:${PATH}"
  export OE_RUNS="${BATS_TEST_TMPDIR}/runs" OE_CLOCK="${BATS_TEST_TMPDIR}/clock" OE_GITHUB="${BATS_TEST_TMPDIR}/github.json"
  export OE_WAIT_INTERVAL=1
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  # oe ready keeps its cache here, so the cache never outlives a test.
  export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache"
  unset OE_WORKTREE_ROOT OE_NOW OE_READ_TIMEOUT
  # 2027-01-15 08:00 UTC
  echo 1800000000 >"${OE_CLOCK}"
  echo '{"issues": []}' >"${OE_GITHUB}"
}

# waits RUN... -- ARGUMENT...: runs oe wait on Epic 1 with the arguments, at 08:00, while oe ready gives the runs, each written as fake-ready.sh reads them.
waits() {
  rm -f "${OE_RUNS}" "${OE_RUNS}.count" "${OE_CLOCK}.sleeps"
  echo 1800000000 >"${OE_CLOCK}"
  while [ "$1" != -- ]; do
    echo "$1" >>"${OE_RUNS}"
    shift
  done
  shift
  touch "${OE_CLOCK}.sleeps"
  run --separate-stderr bash scripts/oe-wait.sh o/r 1 "$@"
}

# Prints how often oe ready ran in the last wait.
runs() {
  grep -c '' "${OE_RUNS}.count"
}

# Prints the seconds of each pause of the last wait, in order.
pauses() {
  tr '\n' ' ' <"${OE_CLOCK}.sleeps"
}

@test "a wait ends at once for an Issue to start while an agent slot is free, and for a hold whatever runs" {
  # what it shows | arguments | the actions of the first run | exit code
  while IFS='|' read -u 4 -r name arguments first code; do
    # shellcheck disable=SC2086 # The arguments are words.
    waits "0 ${first}" -- --timeout 1 ${arguments}
    echo "${name}: exit ${status}, ${output}"
    [ "${status}" -eq "${code}" ]
    [ "${output}" = "$(tr ':/' '\t\n' <<<"${first}")" ]
  done 4<<'CASES'
an Issue to start|--max-agents 3|5:start-owner:no PR yet|0
as many agents as allowed|--max-agents 2|5:start-owner/6:wait-agent/7:wait-agent/8:start-owner|5
one agent fewer than allowed|--max-agents 2|5:start-owner/6:wait-agent/7:start-owner/8:start-owner|0
no agent allowed, as after a failed start|--max-agents 0|5:start-owner|5
three agents, the default cap||5:start-owner/6:wait-agent/7:wait-agent/8:wait-agent|5
a hold with every slot taken|--max-agents 0|5:hold|0
an Issue that waits on a person||5:wait-answer|5
a check that runs||5:wait-ci|5
CASES
}

@test "a changed action returns the new output, while a changed reason or title does not end the wait" {
  waits "0 5:wait-ci:checks pending::Issue 5" "0 5:start-verifier:checks passed::Issue 5" -- --timeout 60
  [ "${status}" -eq 0 ]
  [ "${output}" = $'5\tstart-verifier\tchecks passed\t\tIssue 5' ]
  [ "$(runs)" -eq 2 ]

  waits "0 5:wait-answer" "0 5:start-owner" -- --timeout 60
  [ "${status}" -eq 0 ]
  [ "${output}" = $'5\tstart-owner' ]

  waits "0 5:wait-agent" "0 5:wait-ci" -- --timeout 30
  [ "${status}" -eq 0 ]
  [ "${output}" = $'5\twait-ci' ]

  waits "0 5:wait-ci:no checks yet, 300s after its push::Old title" "0 5:wait-ci:no checks yet, 360s after its push::New title" -- --timeout 4
  [ "${status}" -eq 5 ]
  [ "${output}" = $'5\twait-ci\tno checks yet, 360s after its push\t\tNew title' ]
  [ "$(pauses)" = "1 1 1 1 " ]
}

@test "a failed run ends nothing, and the next one comes a poll interval later" {
  OE_WAIT_INTERVAL=2 waits 1 "0 5:start-owner" -- --timeout 60
  [ "${status}" -eq 0 ]
  [ "${output}" = $'5\tstart-owner' ]
  [ "$(pauses)" = "2 " ]

  # A failure after the first run keeps the latest actions.
  waits "0 5:wait-ci" 1 "0 5:wait-ci" -- --timeout 2
  [ "${status}" -eq 5 ]
  [ "${output}" = $'5\twait-ci' ]
  [ "$(runs)" -eq 3 ]

  # Every run fails until the timeout, while no rate limit is exhausted.
  waits 1 -- --timeout 1
  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  [ "${stderr}" != "${stderr#*oe ready: run 2 failed}" ]
  [ "${stderr}" = "${stderr#*reset}" ]
}

@test "a state that no retry reads differently ends the wait at once with exit 3, oe ready's error, and no next actions" {
  waits 3 -- --timeout 5

  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  [ "${stderr}" = "oe ready: run 1 failed" ]
  [ -z "$(pauses)" ]
}

@test "an exhausted rate limit shows its reset time, and the next run comes at that time" {
  # 08:00:02 and 08:00:05 on the day of the test, whose waits would poll every second without the limit.
  GH_RATE_LIMIT_UNTIL=1800000002 waits 1 "0 5:start-owner" -- --timeout 60
  [ "${status}" -eq 0 ]
  [ "${output}" = $'5\tstart-owner' ]
  [ "$(pauses)" = "2 " ]
  [ "${stderr}" != "${stderr#*GraphQL rate limit*2027-01-15T08:00:02Z}" ]

  GH_REST_RATE_LIMIT_UNTIL=1800000005 waits 1 "0 5:start-verifier" -- --timeout 60
  [ "${status}" -eq 0 ]
  [ "${output}" = $'5\tstart-verifier' ]
  [ "$(pauses)" = "5 " ]
  [ "$(runs)" -eq 2 ]
  [ "${stderr}" != "${stderr#*REST rate limit*2027-01-15T08:00:05Z}" ]
}

@test "a rate limit that resets after the timeout ends the wait at the timeout with an error, after showing the reset time" {
  for limit in GH_RATE_LIMIT_UNTIL GH_REST_RATE_LIMIT_UNTIL; do
    export "${limit}=1800003600"
    waits 1 -- --timeout 1
    unset "${limit}"
    echo "${limit}: ${status} ${stderr}"
    [ "${status}" -eq 1 ]
    [ -z "${output}" ]
    [ "$(pauses)" = "1 " ]
    [ "${stderr}" != "${stderr#*2027-01-15T09:00:00Z}" ]
  done
}

@test "a rate limit read that fails or never returns is an ordinary failed read" {
  GH_FAIL=rate_limit GH_REST_RATE_LIMIT_UNTIL=1800003600 waits 1 -- --timeout 2
  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  [ "$(pauses)" = "1 1 " ]
  [ "${stderr}" = "${stderr#*reset}" ]

  read_limit=1
  seconds_for_the_rest=10
  started="$(/bin/date +%s)"
  GH_HANG=rate_limit OE_READ_TIMEOUT="${read_limit}" waits 1 -- --timeout 0
  [ "$(($(/bin/date +%s) - started))" -le "$((read_limit + seconds_for_the_rest))" ]
  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}

@test "a read of the real oe ready that never returns ends the wait with an error, within the read limit" {
  read_limit=1
  # The run shares the machine, and a hanging read takes 30 seconds.
  seconds_for_the_rest=14
  started="$(/bin/date +%s)"

  GH_HANG=graphql OE_READ_TIMEOUT="${read_limit}" run --separate-stderr bash "${oe}" wait o/r 1 --timeout 0

  [ "$(($(/bin/date +%s) - started))" -le "$((read_limit + seconds_for_the_rest))" ]
  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  [ "${stderr}" != "${stderr#*Epic read failed}" ]
}

@test "an argument it does not know or cannot use is refused before any run" {
  # The last two are arguments that oe wait took once.
  for arguments in "--max-agents 08 --timeout 0" "--timeout soon" "--running 6" "--idle-since 1700000000"; do
    # shellcheck disable=SC2086 # The arguments are words.
    waits "0 5:wait-ci" -- ${arguments}
    echo "${arguments}: exit ${status}, ${output}"
    [ "${status}" -eq 2 ]
    [ -z "${output}" ]
    [ ! -e "${OE_RUNS}.count" ]
  done
}

@test "a second wait for the same Epic while one runs waits on its own, and returns at its timeout" {
  echo "0 5:wait-ci" >"${OE_RUNS}"
  # The first wait stays in its first pause, because its clock directory holds the real sleep only.
  PATH="${PATH#*:}" OE_WAIT_INTERVAL=20 bash scripts/oe-wait.sh o/r 1 --timeout 30 >/dev/null 2>&1 3>&- &
  first=$!
  until [ -s "${OE_RUNS}.count" ]; do /bin/sleep 0.05; done

  run --separate-stderr bash scripts/oe-wait.sh o/r 1 --timeout 1
  kill -0 "${first}"
  pkill -P "${first}" || true
  kill "${first}" 2>/dev/null || true

  [ "${status}" -eq 5 ]
  [ "${output}" = $'5\twait-ci' ]
}

# Which Issues oe ready reads again

# Saves the GitHub state from stdin, and forgets the reads made so far.
github() {
  cat >"${OE_GITHUB}"
  rm -f "${OE_GITHUB}.issue-reads"
}

# Changes the GitHub state with the jq filter $1.
github_changes() {
  jq "$1" "${OE_GITHUB}" >"${OE_GITHUB}.new" && mv "${OE_GITHUB}.new" "${OE_GITHUB}"
}

# Prints the Issues that oe ready read one by one since the last call of this function, in order.
issues_read() {
  sort -n "${OE_GITHUB}.issue-reads" 2>/dev/null | tr '\n' ' '
  rm -f "${OE_GITHUB}.issue-reads"
}

# Runs oe ready on Epic 1, or on $1, and checks that it succeeds.
ready() {
  run --separate-stderr bash "${scripts}/oe-ready.sh" o/r "${1:-1}"
  echo "oe ready ${1:-1}: exit ${status}, ${output}, ${stderr}"
  [ "${status}" -eq 0 ]
}

# Prints the actions of the last run, in the order of its lines.
actions() {
  printf '%s\n' "${lines[@]}" | cut -f2 | tr '\n' ' '
}

one_issue='{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "in_progress"}}]}]}'

@test "the polls of oe wait and a run of oe ready share a cache, so an unchanged Issue is read once" {
  github <<<"${one_issue}"

  run --separate-stderr bash "${oe}" wait o/r 1 --timeout 1

  [ "${status}" -eq 5 ]
  [ "$(actions)" = "wait-ci " ]
  [ "$(grep -c '' "${OE_GITHUB}.polls")" -eq 2 ]
  ready
  [ "$(issues_read)" = "5 " ]
}

@test "between two runs, only an Issue that changed, or whose time came, is read again" {
  # Issue 5 stays as it is. By 08:07 a head with no checks since 07:55 and a marker started at 05:55 pass their limits of 10 minutes and
  # of 2 hours and 10 minutes, and a marker that ended at 07:59 passes its 2 minutes.
  github <<'JSON'
{"issues": [
  {"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "in_progress"}}]},
  {"number": 6, "branch": true, "pull_requests": [{"number": 60, "opened": "07:10", "checks": {"test": "in_progress"}}]},
  {"number": 7, "branch": true, "pull_requests": [{"number": 70, "opened": "07:10", "checks": {"test": "in_progress"}}]},
  {"number": 8, "blocked_by": [{"number": 4, "state": "open"}]},
  {"number": 9, "branch": true, "pull_requests": [{"number": 90, "opened": "07:55"}]},
  {"number": 10, "body": "<!-- oe:working role=owner at=2027-01-15T05:55:00Z -->"},
  {"number": 11, "body": "<!-- oe:working role=owner at=2027-01-15T07:30:00Z start=0123456789abcdef0123456789abcdef -->",
    "comments": [{"by": "OWNER", "at": "07:59", "body": "<!-- oe:end -->\n<!-- start=0123456789abcdef0123456789abcdef -->"}]}
]}
JSON
  OE_NOW=1800000000 ready
  [ "$(actions)" = "wait-ci wait-ci wait-ci wait-dependencies wait-ci wait-agent wait-agent " ]
  [ "$(issues_read)" = "5 6 7 8 9 10 11 " ]

  # A check that finishes, a comment, and a dependency that completes.
  github_changes '(.issues[1].pull_requests[0].checks.test) = "success"
    | .issues[2].comments = [{by: "NONE", at: "07:30", body: "Thanks"}] | .issues[3].blocked_by[0].state = "completed"'
  OE_NOW=1800000420 ready

  [ "$(actions)" = "wait-ci start-verifier wait-ci start-owner hold hold hold " ]
  [ "$(issues_read)" = "6 7 8 9 10 11 " ]
}

@test "a cached line is not reused for another bot or version of the scripts, or from a damaged entry" {
  github <<<"${one_issue}"
  ready
  [ "$(issues_read)" = "5 " ]

  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=skills.bot GIT_CONFIG_VALUE_0=oe-agent
  ready
  [ "$(issues_read)" = "5 " ]

  entry="$(find "${XDG_CACHE_HOME}" -path '*/1/5.json')"
  head -c 20 "${entry}" >"${entry}.half" && mv "${entry}.half" "${entry}"
  ready
  [ "$(actions)" = "wait-ci " ]
  [ "$(issues_read)" = "5 " ]

  # The next version differs only in a comment, so the version alone decides the read.
  mkdir oe-next
  cp "${BATS_TEST_DIRNAME}"/oe* oe-next/
  printf '\n# A later version.\n' >>oe-next/oe-ready.sh
  scripts="${PWD}/oe-next" ready
  [ "$(actions)" = "wait-ci " ]
  [ "$(issues_read)" = "5 " ]
}

@test "a cache that cannot be made or written still gives the next actions" {
  github <<<"${one_issue}"
  # A file where the cache directory would go, as a sandbox that denies the write leaves it unmakeable.
  touch "${XDG_CACHE_HOME}"
  ready
  [ "$(actions)" = "wait-ci " ]
  [ "$(issues_read)" = "5 " ]

  rm "${XDG_CACHE_HOME}"
  ready
  issues_read >/dev/null
  # A later run under a sandbox that denies writes outside the workspace finds the directory but cannot write in it.
  written="$(dirname "$(find "${XDG_CACHE_HOME}" -name 5.json)")"
  chmod 555 "${written}"
  github_changes '.issues[0].comments = [{by: "NONE", at: "07:30", body: "Thanks"}]'
  run --separate-stderr bash "${scripts}/oe-ready.sh" o/r 1
  chmod 755 "${written}"
  [ "${status}" -eq 0 ]
  [ "$(actions)" = "wait-ci " ]
  [ "$(issues_read)" = "5 " ]
}
