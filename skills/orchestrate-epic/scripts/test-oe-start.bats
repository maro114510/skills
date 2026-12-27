#!/usr/bin/env bats
# Tests for oe start, the working marker it writes, and the start command oe ready names on each line.
#
# - Each test writes the GitHub state it needs as JSON, then runs oe against it.
# - testdata/fake-gh.sh stands in for gh, answers every read from that state, and applies every write to it.
# - A bare origin holds main and feat/issue-5, and the shared checkout is a clone of it, so worktrees are real.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

load testdata/watch-helpers
load testdata/version-helpers

setup() {
  bats_require_minimum_version 1.5.0
  # oe ready keeps its cache here, so the cache never outlives a test.
  export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache"
  export OE_STATE_DIR="${BATS_TEST_TMPDIR}/state"
  oe="${BATS_TEST_DIRNAME}/oe"
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  mkdir -p "${tmp}/bin"
  printf '#!/usr/bin/env bash\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' "${BATS_TEST_DIRNAME}" >"${tmp}/bin/gh"
  chmod +x "${tmp}/bin/gh"
  export PATH="${tmp}/bin:${PATH}"
  export OE_GITHUB="${tmp}/github.json"
  # 2027-01-15 08:00 UTC
  export OE_NOW=1800000000
  export GIT_CONFIG_GLOBAL="${tmp}/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  git config --global user.name test
  git config --global user.email test@example.com
  git config --global init.defaultBranch main
  unset OE_WORKTREE_ROOT
  # A test sets only the session ID variables it needs, so the caller's environment never reaches a record.
  unset OE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID
  fake_harness
  fake_version_commands "${tmp}/bin"
  agent="${FAKE_AGENT_DIR}"
  # Agents run under Claude Code unless a test names another harness, and each waits for its release.
  export CLAUDECODE=1 FAKE_AGENT_MODE=release
  # The watcher reads the real clock and counts its limit from OE_NOW, the marker's start, so the limit ends 2 hours
  # from now whatever OE_NOW says, and no agent is stopped while a test still checks it.
  export OE_AGENT_LIMIT=$(($(date -u +%s) - OE_NOW + 7200))

  git init -q --bare "${tmp}/origin.git"
  git clone -q "${tmp}/origin.git" "${tmp}/seed" 2>/dev/null
  echo base >"${tmp}/seed/README"
  git -C "${tmp}/seed" add README
  git -C "${tmp}/seed" commit -q -m base
  git -C "${tmp}/seed" push -q origin main
  git -C "${tmp}/seed" switch -q -c feat/issue-5
  echo work >"${tmp}/seed/work"
  git -C "${tmp}/seed" add work
  git -C "${tmp}/seed" commit -q -m work
  git -C "${tmp}/seed" push -q origin feat/issue-5
  head="$(git -C "${tmp}/seed" rev-parse HEAD)"

  git clone -q "${tmp}/origin.git" "${tmp}/shared"
  cd "${tmp}/shared" || return 1
  wt="${tmp}/shared-oe/issue-5"
  skills="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd -P)"
}

teardown() {
  stop_watchers
}

# Lets the fake agent exit and waits until the watcher for Issue $1, 5 by default, recorded its end, so the next start may run.
finish_agent() {
  eventually 10 test -f "${agent}/pid"
  touch "${agent}/release"
  eventually 10 watcher_done "${1:-5}"
  rm -rf "${agent}"
}

# Saves the GitHub state from stdin.
github() {
  cat >"${OE_GITHUB}"
}

# Saves a state where Issue 5 has its branch and an open PR 15 at the branch head, with its checks passed.
pr_15_passed_checks() {
  jq -n --arg sha "${head}" '{
    default_branch: {checks: {test: "success"}},
    issues: [{
      number: 5,
      branch: true,
      pull_requests: [{number: 15, head_sha: $sha, opened: "07:10", checks: {test: "success"}}]
    }]
  }' >"${OE_GITHUB}"
}

# Prints the working marker lines in Issue 5's body in the saved GitHub state.
marker_lines() {
  jq -r '.issues[0].body // ""' "${OE_GITHUB}" | grep '^<!-- oe:working ' || true
}

marker_start_id() {
  marker_lines | sed -n 's/.* start=\([0-9a-f]\{32\}\) -->$/\1/p'
}

@test "starting an Owner checks out the Issue branch, writes the working marker at the end of the body, and gives the agent the whole prompt" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "body": "## Requirements\n\n- Do it."}]}
JSON

  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  [ -n "${start_id}" ]
  [ "${#lines[@]}" -eq 1 ]
  eventually 10 test -f "${agent}/pid"
  [ "$(cat "${agent}/prompt")" = "Read the SKILL.md at the path below and follow it with the brief below as its arguments.
${skills}/pr-owner/SKILL.md
repo o/r issue 5 base main worktree ${wt} reason no PR yet" ]
  [ "$(git -C "${wt}" branch --show-current)" = feat/issue-5 ]
  [ "$(jq -r '.issues[0].body' "${OE_GITHUB}")" = "## Requirements

- Do it.

<!-- oe:working role=owner at=2027-01-15T08:00:00Z start=${start_id} -->" ]
}

@test "starting a Verifier writes a marker with the SHA it checks out" {
  pr_15_passed_checks

  run --separate-stderr bash "${oe}" start verifier o/r 5

  [ "${status}" -eq 0 ]
  start_id="$(marker_start_id)"
  [ -n "${start_id}" ]
  eventually 10 test -f "${agent}/pid"
  [ "$(sed -n 2p "${agent}/prompt")" = "${skills}/pr-verify/SKILL.md" ]
  [ "$(git -C "${wt}" rev-parse HEAD)" = "${head}" ]
  [ "$(marker_lines)" = "<!-- oe:working role=verifier at=2027-01-15T08:00:00Z sha=${head} start=${start_id} -->" ]
}

@test "a new start replaces the earlier marker and keeps the rest of the body" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true, "body": "Body.\n\n<!-- oe:working role=owner at=2027-01-15T06:00:00Z -->"}]}
JSON

  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  [ "$(jq -r '.issues[0].body' "${OE_GITHUB}")" = "Body.

<!-- oe:working role=owner at=2027-01-15T08:00:00Z start=$(marker_start_id) -->" ]
}

@test "the marker names the session ID from each harness variable, the first set winning" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true}]}
JSON

  # DSH_SESSION_ID and OPENCODE_SESSION_ID also name a harness, so Claude Code's variable is left out beside them.
  for var in OE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID OPENCODE_SESSION_ID; do
    if [ "${var}" = DSH_SESSION_ID ] || [ "${var}" = OPENCODE_SESSION_ID ]; then
      env -u CLAUDECODE "${var}=from-${var}" bash "${oe}" start owner o/r 5 "no PR yet" >/dev/null
    else
      env "${var}=from-${var}" bash "${oe}" start owner o/r 5 "no PR yet" >/dev/null
    fi
    [ "$(marker_lines)" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z session=from-${var} start=$(marker_start_id) -->" ]
    finish_agent
  done

  env -u CLAUDECODE OE_SESSION_ID=first DSH_SESSION_ID=fourth bash "${oe}" start owner o/r 5 "no PR yet" >/dev/null
  [ "$(marker_lines)" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z session=first start=$(marker_start_id) -->" ]
}

@test "a session ID that could break the marker line or holds a slash is left off" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true}]}
JSON

  for id in $'bad\nid' 'a b' 'x -->' 'home/me'; do
    OE_SESSION_ID="${id}" run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"
    [ "${status}" -eq 0 ]
    [ "$(marker_lines)" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z start=$(marker_start_id) -->" ]
    finish_agent
  done
}

# Saves a state where Issue 5 has an open PR 15 whose draft state is $1, true or false, and whose body is $2, with its checks passed.
pr_15_draft() {
  jq -n --arg sha "${head}" --argjson draft "$1" --arg body "${2:-}" '{
    default_branch: {checks: {test: "success"}},
    issues: [{
      number: 5,
      branch: true,
      body: $body,
      pull_requests: [{number: 15, head_sha: $sha, opened: "07:10", draft: $draft, checks: {test: "success"}}]
    }]
  }' >"${OE_GITHUB}"
}

pr_15_is_draft() {
  jq -r '.issues[0].pull_requests[0].draft' "${OE_GITHUB}"
}

# Prints the numbers of the PRs that a start converted to a draft, on one line.
converted() {
  jq -r '(.converted_to_draft // []) | map(tostring) | join(" ")' "${OE_GITHUB}"
}

@test "an Owner start converts a PR that is ready for review to a draft and writes the time of the conversion into the marker" {
  pr_15_draft false

  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  [ "$(pr_15_is_draft)" = true ]
  [ "$(converted)" = 15 ]
  [ "$(marker_lines)" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z drafted=2027-01-15T08:00:00Z start=$(marker_start_id) -->" ]
}

@test "an Owner start writes the time GitHub records for the conversion, not the time of its own clock" {
  pr_15_draft false
  jq '.issues[0].pull_requests[0].converted_at = "08:01"' "${OE_GITHUB}" >"${OE_GITHUB}.new" && mv "${OE_GITHUB}.new" "${OE_GITHUB}"

  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  [ "$(converted)" = 15 ]
  [ "$(marker_lines)" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z drafted=2027-01-15T08:01:00Z start=$(marker_start_id) -->" ]
}

@test "a conversion that returns no event time is reported, and the marker holds no time" {
  pr_15_draft false
  jq '.issues[0].pull_requests[0].no_conversion_event = true' "${OE_GITHUB}" >"${OE_GITHUB}.new" && mv "${OE_GITHUB}.new" "${OE_GITHUB}"

  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  [ "$(converted)" = 15 ]
  grep -qF "converted PR #15 to a draft, but GitHub returned no time for it" <<<"${stderr}"
  [ "$(marker_lines)" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z start=$(marker_start_id) -->" ]
}

@test "a Verifier start converts nothing, and a PR that is already a draft is not converted again" {
  pr_15_draft false

  run --separate-stderr bash "${oe}" start verifier o/r 5

  [ "${status}" -eq 0 ]
  [ "$(pr_15_is_draft)" = false ]
  [ -z "$(converted)" ]
  [ "$(marker_lines)" = "<!-- oe:working role=verifier at=2027-01-15T08:00:00Z sha=${head} start=$(marker_start_id) -->" ]
  finish_agent

  pr_15_draft true
  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  [ -z "$(converted)" ]
  [ "$(marker_lines)" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z start=$(marker_start_id) -->" ]
}

@test "a failed conversion still starts the Owner, and a later start carries the time over" {
  pr_15_draft false "<!-- oe:working role=owner at=2027-01-15T06:00:00Z drafted=2027-01-15T06:30:00Z start=0123456789abcdef0123456789abcdef -->"

  GH_FAIL=convertPullRequestToDraft run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  [ "$(pr_15_is_draft)" = false ]
  [ -z "$(converted)" ]
  grep -qF "converting PR #15 to a draft failed" <<<"${stderr}"
  eventually 10 test -f "${agent}/pid"
  [ "$(marker_lines)" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z drafted=2027-01-15T06:30:00Z start=$(marker_start_id) -->" ]
  finish_agent

  run --separate-stderr bash "${oe}" start verifier o/r 5

  [ "${status}" -eq 0 ]
  [ "$(marker_lines)" = "<!-- oe:working role=verifier at=2027-01-15T08:00:00Z sha=${head} drafted=2027-01-15T06:30:00Z start=$(marker_start_id) -->" ]
}

@test "a PR whose read fails still lets the Owner start, with no conversion" {
  pr_15_draft false

  GH_FAIL=repos/o/r/pulls run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  grep -qF "not converting the PR to a draft" <<<"${stderr}"
  [ -z "$(converted)" ]
  [ "$(marker_lines)" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z start=$(marker_start_id) -->" ]
}

@test "an Owner start whose Issue body cannot be read exits 1 before converting the PR" {
  pr_15_draft false

  GH_FAIL="issues/5 --jq" run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 1 ]
  [ "$(pr_15_is_draft)" = false ]
  [ -z "$(converted)" ]
  [ -z "$(marker_lines)" ]
}

@test "an Owner start on an Issue with no open PR converts nothing" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true}]}
JSON

  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  [ -z "$(converted)" ]
  [ "$(marker_lines)" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z start=$(marker_start_id) -->" ]
}

@test "with skills.oe.markReady set to false, an Owner start converts nothing" {
  git config --global skills.oe.markReady false
  pr_15_draft false

  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  [ "$(pr_15_is_draft)" = false ]
  [ -z "$(converted)" ]
  [ "$(marker_lines)" = "<!-- oe:working role=owner at=2027-01-15T08:00:00Z start=$(marker_start_id) -->" ]
}

@test "with skills.oe.markReady set to a value git cannot read as a boolean, an Owner start still converts the PR" {
  git config --global skills.oe.markReady flase
  pr_15_draft false

  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  [ "$(pr_15_is_draft)" = true ]
  [ "$(converted)" = 15 ]
}

@test "oe ready waits for the agent an Owner start left, until it pushes" {
  github <<'JSON'
{"issues": [{"number": 5}]}
JSON

  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"
  [ "${status}" -eq 0 ]

  run bash "${oe}" ready o/r 1
  [ "$(printf '%s\n' "${lines[@]}" | awk -F '\t' '$1 == 5 { print $2 }')" = wait-agent ]
}

@test "starting an Owner for an Issue whose branch is not on origin creates it locally from the base" {
  github <<'JSON'
{"issues": [{"number": 6}]}
JSON

  run --separate-stderr bash "${oe}" start owner o/r 6 "no PR yet"

  [ "${status}" -eq 0 ]
  [ "$(git -C "${tmp}/shared-oe/issue-6" branch --show-current)" = feat/issue-6 ]
  [ "$(git -C "${tmp}/shared-oe/issue-6" rev-parse HEAD)" = "$(git -C "${tmp}/seed" rev-parse main)" ]
  run git -C "${tmp}/origin.git" rev-parse --verify --quiet refs/heads/feat/issue-6
  [ "${status}" -ne 0 ]
}

@test "oe start reads and writes no file under the state directory" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true}]}
JSON
  mkdir -p "${OE_STATE_DIR}"
  chmod 000 "${OE_STATE_DIR}"

  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"
  chmod 755 "${OE_STATE_DIR}"

  [ "${status}" -eq 0 ]
  [ -z "$(ls -A "${OE_STATE_DIR}")" ]
}

@test "a start whose marker write fails exits 1, starts no agent, and removes the worktree and the run record" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true}]}
JSON

  GH_FAIL="-X PATCH" run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  [ ! -e "${wt}" ]
  watcher_done
  sleep 1
  [ ! -e "${agent}/pid" ]
}

@test "a Verifier whose brief is refused exits with the brief's code, writes no marker, and removes the worktree it created" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true}]}
JSON

  run --separate-stderr bash "${oe}" start verifier o/r 5

  [ "${status}" -eq 4 ]
  [ -z "${output}" ]
  [ ! -e "${wt}" ]
  [ -z "$(marker_lines)" ]
  watcher_done
}

@test "a start whose worktree path holds a directory oe did not create exits 3, which no retry changes, and writes no marker" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true}]}
JSON
  mkdir -p "${wt}"
  echo mine >"${wt}/notes"

  run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  [ "$(cat "${wt}/notes")" = mine ]
  [ -z "$(marker_lines)" ]
}

@test "a start preserves a manually created worktree of the same clone and writes no marker" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true}]}
JSON
  git worktree add -q -b feat/issue-5 "${wt}" origin/feat/issue-5
  echo mine >"${wt}/notes"

  run --separate-stderr bash "${oe}" start owner o/r 5

  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  [ "$(cat "${wt}/notes")" = mine ]
  [ "$(git -C "${wt}" branch --show-current)" = feat/issue-5 ]
  [ -z "$(marker_lines)" ]
}

@test "a start from a copy of oe with no pr-owner skill beside it exits 3, which no retry changes, and creates nothing" {
  github <<'JSON'
{"issues": [{"number": 5, "branch": true}]}
JSON
  mkdir -p "${tmp}/copy/orchestrate-epic"
  cp -R "${BATS_TEST_DIRNAME}" "${tmp}/copy/orchestrate-epic/scripts"

  run --separate-stderr bash "${tmp}/copy/orchestrate-epic/scripts/oe" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 3 ]
  [ -z "${output}" ]
  [ ! -e "${wt}" ]
  [ -z "$(marker_lines)" ]
}

@test "invalid arguments start nothing" {
  run --separate-stderr bash "${oe}" start owner o/r five

  [ "${status}" -eq 2 ]

  run --separate-stderr bash "${oe}" start owner o/r 5 --claim "no PR yet"

  [ "${status}" -eq 2 ]

  run --separate-stderr bash "${oe}" start verifier o/r 5 "a reason"

  [ "${status}" -eq 2 ]
  [ ! -e "${tmp}/shared-oe" ]
}

@test "an OE_START_WAIT that is not whole seconds above 0 exits 2 and starts nothing" {
  for bad in 0 -1 1.5 abc '1 + 1' 01; do
    OE_START_WAIT="${bad}" CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

    [ "${status}" -eq 2 ]
    [ "${stderr_lines[0]}" = 'OE_START_WAIT must be whole seconds above 0' ]
  done
  [ -z "$(marker_start_id)" ]
  [ ! -e "${tmp}/shared-oe" ]
}

@test "each oe ready line names the start command for its action, and leaves it empty for a wait" {
  jq -n --arg sha "${head}" '{
    issues: [
      {number: 5, branch: true, pull_requests: [{number: 15, head_sha: $sha, opened: "07:10", checks: {test: "success"}}]},
      {number: 6},
      {number: 7, branch: true, pull_requests: [{number: 17, opened: "07:10", checks: {test: "in_progress"}}]}
    ]
  }' >"${OE_GITHUB}"

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  IFS=$'\t' read -r n action _ start _ <<<"${lines[0]}"
  [ "${n} ${action}" = "5 start-verifier" ]
  [ "${start}" = "bash '${BATS_TEST_DIRNAME}/oe' start verifier o/r 5" ]
  IFS=$'\t' read -r n action reason start _ <<<"${lines[1]}"
  [ "${n} ${action}" = "6 start-owner" ]
  [ "${start}" = "bash '${BATS_TEST_DIRNAME}/oe' start owner o/r 6 '${reason}'" ]
  # read would take the title for the empty command, because a tab is whitespace to it.
  [ "$(awk -F '\t' '{ print $1 " " $2 }' <<<"${lines[2]}")" = "7 wait-ci" ]
  [ -z "$(awk -F '\t' '{ print $4 }' <<<"${lines[2]}")" ]
}
