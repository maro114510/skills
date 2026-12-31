#!/usr/bin/env bats
# Tests for oe-start.sh alone: the claim on the host, the working marker, the conversion of the PR, and the launch of the watcher.
#
# - Each test writes the GitHub state it needs as JSON. testdata/path/gh answers every read from it and applies every write.
# - oe-start.sh runs from a directory where testdata/start-bin/oe stands in for oe worktree and oe brief, whose own suites
#   test them, and testdata/start-bin/oe-watch.sh for the watcher, which records what it was started with.
# - test-oe-watch.bats runs oe start with the real worktree, brief, watcher, and end.
# - The scripts run under the system's Bash, which is the oldest one they support where that is 3.2, and starts fastest.
#   Bats waits for every process that holds its descriptor 3, such as the timer of a read, so no script gets it.
# shellcheck disable=SC2030,SC2031 # Each test sets start_id for itself, in the subshell Bats runs it in.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup_file() {
  mkdir "${BATS_FILE_TMPDIR}/system-bash"
  ln -s /bin/bash "${BATS_FILE_TMPDIR}/system-bash/bash"
  export GIT_CONFIG_NOSYSTEM=1
  export GIT_CONFIG_GLOBAL="${BATS_FILE_TMPDIR}/gitconfig"
  : >"${GIT_CONFIG_GLOBAL}"
  # oe-start.sh finds the agents' skills from its own directory, and nothing here writes into these links.
  mkdir -p "${BATS_FILE_TMPDIR}/skills/orchestrate-epic/scripts"
  cd "${BATS_FILE_TMPDIR}/skills" || return 1
  ln -s "${BATS_TEST_DIRNAME}"/oe-*.sh "${BATS_TEST_DIRNAME}"/oe-*.jq orchestrate-epic/scripts/
  ln -sf "${BATS_TEST_DIRNAME}"/testdata/start-bin/* orchestrate-epic/scripts/
  ln -s "${BATS_TEST_DIRNAME}/../../pr-owner" "${BATS_TEST_DIRNAME}/../../pr-verify" .
  # What each test gets a copy of: the shared checkout, and a bin whose sleep shortens oe start's polls.
  mkdir -p "${BATS_FILE_TMPDIR}/case/bin" "${BATS_FILE_TMPDIR}/case/calls"
  git init -q --template= "${BATS_FILE_TMPDIR}/case/shared"
  # Only the name of the harness matters, because no test here starts it.
  for name in claude opencode dsh; do
    ln -s "${BATS_TEST_DIRNAME}/testdata/fake-agent.sh" "${BATS_FILE_TMPDIR}/case/bin/${name}"
  done
  ln -s "${BATS_TEST_DIRNAME}/testdata/watch-bin/sleep" "${BATS_FILE_TMPDIR}/case/bin/sleep"
}

setup() {
  bats_require_minimum_version 1.5.0
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  skills="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd -P)"
  copy="${BATS_FILE_TMPDIR}/skills"
  start="${copy}/orchestrate-epic/scripts/oe-start.sh"
  cp -RP "${BATS_FILE_TMPDIR}/case/." "${tmp}"
  cd "${tmp}/shared" || return 1
  export GIT_CONFIG_GLOBAL="${tmp}/gitconfig"
  export PATH="${tmp}/bin:${BATS_TEST_DIRNAME}/testdata/path:${BATS_FILE_TMPDIR}/system-bash:${PATH}"
  export OE_GITHUB="${tmp}/github.json"
  # 2027-01-15 08:00 UTC
  export OE_NOW=1800000000
  # A test sets only the session variables it needs, so the caller's environment never reaches a record.
  unset OE_WORKTREE_ROOT OE_START_WAIT OE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID OPENCODE_SESSION_ID GH_TOKEN
  export CLAUDECODE=1
  export FAKE_START_DIR="${tmp}/calls"
  wt="${tmp}/shared-oe/issue-5"
  record="${tmp}/shared-oe/.oe-runs/issue-5"
  head=0123456789012345678901234567890123456789
  printf '%s\n' '{"issues": [{"number": 5, "branch": true}]}' >"${OE_GITHUB}"
}

teardown() {
  [ ! -s "${tmp}/live" ] || xargs kill <"${tmp}/live" 2>/dev/null || true
}

start() {
  run --separate-stderr bash "${start}" "$@" 3>&-
}

start_owner() {
  start owner o/r 5 "no PR yet"
}

# Reads the saved GitHub state once: body is Issue 5's body, marker its working marker lines, start_id the start ID in the
# marker, and drafts the draft state of its PR and the numbers of the PRs that a start converted to a draft.
read_state() {
  local line
  marker="" start_id=""
  body="$(jq -r '"\(.issues[0].pull_requests[0].draft) \((.converted_to_draft // []) | map(tostring) | join(" "))\n\(.issues[0].body // "")"' "${OE_GITHUB}")"
  drafts="${body%%$'\n'*}"
  body="${body#*$'\n'}"
  while IFS= read -r line; do
    [[ "${line}" != '<!-- oe:working '* ]] || marker+="${marker:+$'\n'}${line}"
  done <<<"${body}"
  [[ ! "${marker}" =~ \ start=([0-9a-f]{32})\ --\>$ ]] || start_id="${BASH_REMATCH[1]}"
}

# Prints the arguments the watcher was started with, one per line.
watcher_args() {
  cat "${FAKE_START_DIR}/watcher"
}

# Succeeds when the run left nothing: no marker, no watcher, no worktree, and no run record.
started_nothing() {
  read_state
  [ -z "${marker}" ] && [ ! -e "${FAKE_START_DIR}/watcher" ] && [ ! -e "${wt}" ] && [ ! -e "${record}" ]
}

# Saves a state where Issue 5 has the body $2 and an open PR 15 whose draft state is $1, with the fields of the JSON object $3.
pr_15() {
  jq -n --arg sha "${head}" --argjson draft "$1" --arg body "${2:-}" --argjson more "${3:-"{}"}" '{issues: [{
    number: 5, branch: true, body: $body,
    pull_requests: [{number: 15, head_sha: $sha, opened: "07:10", draft: $draft, checks: {test: "success"}} + $more]}]}' >"${OE_GITHUB}"
}

@test "starting an Owner writes the working marker at the end of the body and starts the watcher with the prompt, the marker's start, and a run log" {
  jq -n '{issues: [{number: 5, branch: true, body: "## Requirements\n\n- Do it."}]}' >"${OE_GITHUB}"

  # oe-version.sh defines version_read, which waits for what is installed to be read. The agent can install over it, and
  # a marker would stay behind a start that ended there, so oe start calls it before either.
  version_read() {
    echo "version read with $(grep -c oe:working "${OE_GITHUB}") markers" >>"${FAKE_START_DIR}/oe"
  }
  export -f version_read
  GH_TOKEN=person-token OE_BOT_ID=1 start_owner

  [ "${status}" -eq 0 ]
  read_state
  log="${tmp}/shared-oe/.oe-logs/issue-5-${start_id}.log"
  [ "${output}" = "Started an Owner on Issue #5 with start ${start_id}; its run log is ${log}" ]
  [ "${body}" = "## Requirements

- Do it.

<!-- oe:working role=owner at=2027-01-15T08:00:00Z start=${start_id} -->" ]
  [ "$(<"${FAKE_START_DIR}/oe")" = "worktree add 5 --start-id ${start_id}
brief owner o/r 5 ${wt} no PR yet
version read with 0 markers" ]
  [ "$(watcher_args)" = "o/r
5
2027-01-15T08:00:00Z
${start_id}
${wt}
claude
${record}
1800000000
owner" ]
  [ "$(<"${record}/prompt")" = "Read the SKILL.md at the path below and follow it with the brief below as its arguments.
${skills}/pr-owner/SKILL.md
the brief" ]
  [ "$(<"${record}/start")" = "${start_id}" ]
  # The agent keeps the token the session had. The watcher's output goes to the run log.
  [ "$(<"${FAKE_START_DIR}/env")" = "GH_TOKEN=person-token OE_BOT_ID=unset" ]
  [ "$(<"${log}")" = "the watcher ran" ]
}

@test "starting a Verifier writes a marker with the SHA it checks out, and converts no PR that is ready for review" {
  pr_15 false

  FAKE_WORKTREE_HEAD="${head}" start verifier o/r 5

  [ "${status}" -eq 0 ]
  read_state
  [ "${marker}" = "<!-- oe:working role=verifier at=2027-01-15T08:00:00Z sha=${head} start=${start_id} -->" ]
  [ "${drafts}" = "false " ]
  [ "$(<"${FAKE_START_DIR}/oe")" = "worktree add 5 --detach --start-id ${start_id}
brief verifier o/r 5 ${wt}" ]
  [ "$(watcher_args | tail -n 1)" = verifier ]
  [ "$(sed -n 2p "${record}/prompt")" = "${skills}/pr-verify/SKILL.md" ]
}

@test "a new start takes over from an earlier one: it replaces the run record of dead processes and the marker, keeps the rest of the body, and converts no draft again" {
  pr_15 true "Body.

<!-- oe:working role=owner at=2027-01-15T06:00:00Z drafted=2027-01-15T06:30:00Z start=0123456789abcdef0123456789abcdef -->"
  mkdir -p "${record}"
  sleep 0 &
  dead=$!
  wait "${dead}"
  for f in owner watcher agent left-behind; do echo "${dead}" >"${record}/${f}"; done

  OE_SESSION_ID=session-1 start_owner

  [ "${status}" -eq 0 ]
  [ -e "${FAKE_START_DIR}/watcher" ]
  [ ! -e "${record}/left-behind" ]
  read_state
  [ "${drafts}" = "true " ]
  [ "${body}" = "Body.

<!-- oe:working role=owner at=2027-01-15T08:00:00Z session=session-1 drafted=2027-01-15T06:30:00Z start=${start_id} -->" ]
}

# Prints the session ID harness_session_id reads with only the variables given, or a dash for none.
session_id() {
  local id
  # shellcheck disable=SC2016 # $1 expands in the bash -c child, not here.
  id="$(env "$@" bash -c 'source "$1"; harness_session_id' _ "${BATS_TEST_DIRNAME}/oe-config.sh")"
  printf '%s\n' "${id:--}"
}

@test "the session ID comes from each harness variable, the first set winning" {
  for var in OE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID OPENCODE_SESSION_ID; do
    [ "$(session_id "${var}=from-${var}")" = "from-${var}" ] || {
      echo "wrong session ID from ${var}"
      return 1
    }
  done
  [ "$(session_id OE_SESSION_ID=first DSH_SESSION_ID=fourth)" = first ]
  [ "$(session_id CLAUDE_CODE_SESSION_ID=second OE_SESSION_ID=first)" = first ]
}

@test "a session ID that could break the marker line or holds a slash is left off" {
  for id in $'bad\nid' 'a b' 'x -->' 'a--b' 'home/me'; do
    [ "$(session_id "OE_SESSION_ID=${id}")" = - ] || {
      echo "not left off: ${id}"
      return 1
    }
  done
}

@test "an Owner start converts a PR that is ready for review and writes the time GitHub records for it, not that of its own clock" {
  # A value git cannot read as a boolean leaves the conversion on.
  git config --global skills.oe.markReady flase
  pr_15 false "" '{"converted_at": "08:01"}'

  start_owner

  [ "${status}" -eq 0 ]
  read_state
  [ "${drafts}" = "true 15" ]
  [ "${marker}" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z drafted=2027-01-15T08:01:00Z start=${start_id} -->" ]
}

@test "a conversion that returns no event time is reported, and the marker holds no time" {
  pr_15 false "" '{"no_conversion_event": true}'

  start_owner

  [ "${status}" -eq 0 ]
  read_state
  [ "${drafts}" = "true 15" ]
  grep -qF "converted PR #15 to a draft, but GitHub returned no time for it" <<<"${stderr}"
  [ "${marker}" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z start=${start_id} -->" ]
}

@test "a failed conversion still starts the Owner, and the marker carries the time of the earlier one over" {
  pr_15 false "<!-- oe:working role=owner at=2027-01-15T06:00:00Z drafted=2027-01-15T06:30:00Z start=0123456789abcdef0123456789abcdef -->"

  GH_FAIL=convertPullRequestToDraft start_owner

  [ "${status}" -eq 0 ]
  read_state
  [ "${drafts}" = "false " ]
  grep -qF "converting PR #15 to a draft failed" <<<"${stderr}"
  [ -e "${FAKE_START_DIR}/watcher" ]
  [ "${marker}" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z drafted=2027-01-15T06:30:00Z start=${start_id} -->" ]
}

@test "a PR whose read fails still lets the Owner start, with no conversion" {
  pr_15 false

  GH_FAIL=repos/o/r/pulls start_owner

  [ "${status}" -eq 0 ]
  grep -qF "not converting the PR to a draft" <<<"${stderr}"
  read_state
  [ "${drafts}" = "false " ]
  [ "${marker}" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z start=${start_id} -->" ]
}

@test "with skills.oe.markReady set to false, an Owner start converts nothing" {
  git config --global skills.oe.markReady false
  pr_15 false

  start_owner

  [ "${status}" -eq 0 ]
  read_state
  [ "${drafts}" = "false " ]
  [ "${marker}" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z start=${start_id} -->" ]
}

@test "an Owner start whose Issue body cannot be read exits 1 before converting the PR" {
  pr_15 false

  GH_FAIL="issues/5 --jq" start_owner

  [ "${status}" -eq 1 ]
  read_state
  [ "${drafts}" = "false " ]
  started_nothing
}

@test "a start whose marker write fails exits 1, starts no agent, and removes the worktree and the run record" {
  GH_FAIL="-X PATCH" start_owner

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  started_nothing
  [ "$(tail -n 1 "${FAKE_START_DIR}/oe" | cut -d ' ' -f 1-4)" = "worktree remove 5 --start-id" ]
}

@test "a refused brief or worktree ends the start with its exit status, no marker, and no run record" {
  FAKE_BRIEF_STATUS=4 start verifier o/r 5
  [ "${status}" -eq 4 ]
  [ -z "${output}" ]
  started_nothing

  FAKE_WORKTREE_STATUS=3 start_owner
  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  started_nothing
}

@test "a run log or a session store that cannot be made writes no marker, starts no agent, and removes the worktree and the run record" {
  mkdir -p "${tmp}/shared-oe"
  echo "not a directory" >"${tmp}/shared-oe/.oe-logs"
  start_owner
  [ "${status}" -eq 1 ]
  started_nothing

  rm "${tmp}/shared-oe/.oe-logs"
  ln -s "${BATS_TEST_DIRNAME}/testdata/start-bin/no-sessions-mkdir" "${tmp}/bin/mkdir"
  env -u CLAUDECODE DSH_SESSION_ID=session-1 bash "${start}" owner o/r 5 "no PR yet" >/dev/null 2>"${tmp}/stderr" && return 1
  grep -qF "cannot create the session store" "${tmp}/stderr"
  started_nothing
}

@test "a DeepSeek Harness start names a session store of its own beside the run log, which YAML reads whatever its path holds" {
  export OE_WORKTREE_ROOT="${tmp}/it's-oe"
  unset CLAUDECODE

  DSH_SESSION_ID=session-1 start_owner

  [ "${status}" -eq 0 ]
  start_id="$(watcher_args | sed -n 4p)"
  [ "$(watcher_args | sed -n 6p)" = dsh ]
  [ "$(<"${OE_WORKTREE_ROOT}/.oe-runs/issue-5/session-store.yml")" = "- id: session-persistence-jsonl
  name: '@deepseek-ai/dsh-session-persistence-jsonl'
  config:
    root: '${tmp}/it''s-oe/.oe-logs/issue-5-${start_id}.sessions'" ]
  [ -d "${OE_WORKTREE_ROOT}/.oe-logs/issue-5-${start_id}.sessions" ]
}

@test "with no harness variable, two of them, or a harness that is not on PATH, oe start exits 3, which no retry changes, and starts nothing" {
  DSH_SESSION_ID=session-1 start_owner
  [ "${status}" -eq 3 ]
  [[ "${stderr}" == *"CLAUDECODE"*"DSH_SESSION_ID"* ]] || false

  rm "${tmp}/bin/claude"
  PATH="${tmp}/bin:/usr/bin:/bin:/usr/sbin:/sbin" start_owner
  [ "${status}" -eq 3 ]
  [[ "${stderr}" == *"claude is not on PATH"* ]] || false

  unset CLAUDECODE
  start_owner
  [ "${status}" -eq 3 ]
  [[ "${stderr}" == *"no harness"* ]] || false

  started_nothing
  [ ! -e "${tmp}/shared-oe" ]
}

@test "a start with no pr-owner skill beside it exits 3, which no retry changes, and creates nothing" {
  mkdir -p "${tmp}/copy/orchestrate-epic"
  cp -RP "${copy}/orchestrate-epic/scripts" "${tmp}/copy/orchestrate-epic/scripts"

  run --separate-stderr bash "${tmp}/copy/orchestrate-epic/scripts/oe-start.sh" owner o/r 5 "no PR yet" 3>&-

  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  [[ "${stderr}" == *"pr-owner/SKILL.md"* ]] || false
  started_nothing
}

@test "invalid arguments start nothing" {
  start owner o/r five
  [ "${status}" -eq 2 ]
  start owner o/r 5 --claim "no PR yet"
  [ "${status}" -eq 2 ]
  start verifier o/r 5 "a reason"
  [ "${status}" -eq 2 ]
  for bad in 0 -1 1.5 abc '1 + 1' 01; do
    OE_START_WAIT="${bad}" start_owner
    [ "${status}" -eq 2 ]
    [ "${stderr_lines[0]}" = 'OE_START_WAIT must be whole seconds above 0' ]
  done
  [ ! -e "${tmp}/shared-oe" ]
}

# Starts a process that runs until the test ends and prints its process ID. It leads a group of its own.
live() {
  perl -e 'setpgrp(0, 0); exec "sleep", "1000"' </dev/null >/dev/null 2>&1 3>&- &
  echo $! | tee -a "${tmp}/live"
}

@test "oe start starts nothing while an owner, a watcher, or an agent of an earlier start runs on this host" {
  pid="$(live)"
  for name in owner watcher agent; do
    # The agent is found by its process group, so its record is read only once the group exists.
    for _ in $(seq 100); do kill -0 -- "-${pid}" 2>/dev/null && break || sleep 0.02; done
    rm -rf "${record}"
    mkdir -p "${record}"
    echo "${pid}" >"${record}/${name}"

    start_owner

    [ "${status}" -eq 5 ]
    [[ "${stderr}" == *"still runs on this host"* ]] || false
    [ "$(ls "${record}")" = "${name}" ]
    read_state
    [ -z "${marker}" ]
    [ ! -e "${FAKE_START_DIR}/watcher" ]
  done
}

@test "a watcher that exits before it runs makes oe start fail instead of reporting the start" {
  FAKE_WATCHER=exits start_owner

  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *"the watcher did not start"* ]] || false
  [ -z "${output}" ]
  [ ! -e "${wt}" ]
  [ ! -e "${record}" ]
}

@test "oe start returns after its wait while the watcher is still being launched, and the record names that watcher, so a second start starts nothing" {
  # The stand-in counts oe start's polls and never takes the record over. The default wait would be 100 polls.
  ln -sf "${BATS_TEST_DIRNAME}/testdata/start-bin/counted-sleep" "${tmp}/bin/sleep"
  export OE_START_WAIT=1

  FAKE_WATCHER=held start_owner

  [ "${status}" -eq 0 ]
  read_state
  [ "$(grep -c '^0\.1$' "${FAKE_START_DIR}/sleeps")" -eq 10 ]
  # The record still names oe start as its owner, so the watcher has not taken the record over yet.
  [ -s "${record}/owner" ]
  watcher="$(<"${record}/watcher")"
  echo "${watcher}" >>"${tmp}/live"
  kill -0 "${watcher}"

  start_owner

  [ "${status}" -eq 5 ]
  [[ "${marker}" == *" start=${start_id} -->" ]] || false
}
