#!/usr/bin/env bats
# Tests for the whole life of an agent: oe start, its worktree and brief, the watcher, and oe end, run as a session runs them.
#
# - testdata/path/gh stands in for gh, and testdata/fake-agent.sh for the harness. Everything else is real.
# - A bare origin holds main and feat/issue-5, and the shared checkout is a clone of it, so worktrees are real.
# - What each command does alone is in its own suite: test-oe-start.bats, test-oe-watch-process.bats, and test-oe-end.bats.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

load testdata/watch-helpers
load testdata/version-helpers

setup() {
  bats_require_minimum_version 1.5.0
  export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache"
  # Nothing here may read or write the state directory, so it can be neither.
  export OE_STATE_DIR="${BATS_TEST_TMPDIR}/state"
  mkdir -m 000 "${OE_STATE_DIR}"
  oe="${BATS_TEST_DIRNAME}/oe"
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  mkdir "${tmp}/bin"
  fake_harness
  fake_version_commands "${tmp}/bin"
  ln -s "${BATS_TEST_DIRNAME}/testdata/watch-bin/sleep" "${tmp}/bin/sleep"
  export PATH="${tmp}/bin:${BATS_TEST_DIRNAME}/testdata/path:${PATH}"
  export OE_GITHUB="${tmp}/github.json"
  # The watcher counts its limit from the marker's start, so the marker takes the real clock.
  unset OE_NOW OE_WORKTREE_ROOT OE_SESSION_ID CODEX_THREAD_ID
  export GIT_CONFIG_GLOBAL="${tmp}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  printf '[user]\nname = test\nemail = test@example.com\n[init]\ndefaultBranch = main\n' >"${GIT_CONFIG_GLOBAL}"
  export FAKE_AGENT_MODE=release
  agent="${FAKE_AGENT_DIR}"

  git init -q --bare "${tmp}/origin.git"
  git clone -q "${tmp}/origin.git" "${tmp}/shared" 2>/dev/null
  cd "${tmp}/shared" || return 1
  git commit -q --allow-empty -m base
  git push -q origin main
  git commit -q --allow-empty -m work
  git push -q origin HEAD:refs/heads/feat/issue-5
  head="$(git rev-parse HEAD)"
  git reset -q --hard origin/main
  wt="${tmp}/shared-oe/issue-5"
  skills="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd -P)"
}

teardown() {
  stop_watchers
  chmod 700 "${OE_STATE_DIR}"
}

alive() {
  kill -0 "$1" 2>/dev/null
}

# Prints the bodies of Issue 5's comments, one per line, with each line break written as |.
comment_bodies() {
  jq -r '.issues[0].comments // [] | .[].body | gsub("\n"; "|")' "${OE_GITHUB}"
}

# Succeeds when Issue 5's only comment is the end record of start $1, and its fields say the agent ended as $2.
ended_as() {
  local bodies
  bodies="$(comment_bodies)"
  [[ "${bodies}" != *$'\n'* && "${bodies}" == "<!-- oe:end -->|<!-- start=$1 -->|"*"|ended=$2|"* ]]
}

# Lets the agent exit once it runs, and waits until its watcher is done.
release_agent() {
  eventually 10 test -s "${agent}/env"
  touch "${agent}/release"
  eventually 15 watcher_done
}

@test "an Owner runs in the Issue branch's worktree while oe start has returned, and once it exits its end is recorded and its worktree removed" {
  printf '%s\n' '{"issues": [{"number": 5, "branch": true}]}' >"${OE_GITHUB}"

  CLAUDECODE=1 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  start_id="$(jq -r '.issues[0].body' "${OE_GITHUB}" | sed -n 's/^<!-- oe:working .* start=\([0-9a-f]\{32\}\) -->$/\1/p')"
  log="${tmp}/shared-oe/.oe-logs/issue-5-${start_id}.log"
  [ "${output}" = "Started an Owner on Issue #5 with start ${start_id}; its run log is ${log}" ]
  eventually 10 test -s "${agent}/env"
  alive "$(cat "${agent}/pid")"
  [ "$(cat "${agent}/name")" = claude ]
  [ "$(cat "${agent}/cwd")" = "${wt}" ]
  [ "$(git -C "${wt}" branch --show-current)" = feat/issue-5 ]
  [ "$(git -C "${wt}" rev-parse HEAD)" = "${head}" ]
  [ "$(cat "${agent}/prompt")" = "Read the SKILL.md at the path below and follow it with the brief below as its arguments.
${skills}/pr-owner/SKILL.md
repo o/r issue 5 base main worktree ${wt} reason no PR yet" ]
  [ -z "$(comment_bodies)" ]
  run bash "${oe}" ready o/r 1
  [ "$(cut -f1,2 <<<"${output}")" = $'5\twait-agent' ]

  release_agent

  ended_as "${start_id}" exit:0
  [ ! -e "${wt}" ]
  run git show-ref --verify --quiet refs/heads/feat/issue-5
  [ "${status}" -eq 1 ]
  grep -q 'the agent exited with status 0' "${log}"
  grep -q 'recorded the end' "${log}"
}

@test "a Verifier under DeepSeek Harness runs at the PR head and outlives the process group that ran oe start, and its session store outlives its worktree" {
  jq -n --arg sha "${head}" '{issues: [{number: 5, branch: true,
    pull_requests: [{number: 15, head_sha: $sha, opened: "07:10", checks: {test: "success"}}]}]}' >"${OE_GITHUB}"
  # The session's shell runs oe start in a process group of its own, which a harness kills when the session stops.
  DSH_SESSION_ID=session-1 perl -e 'setpgrp(0, 0); exec @ARGV' \
    bash -c "bash '${oe}' start verifier o/r 5 >/dev/null 2>&1; touch '${tmp}/returned'; exec /bin/sleep 100" 3>&- &
  session=$!
  eventually 20 test -e "${tmp}/returned"
  eventually 10 test -s "${agent}/env"

  kill -KILL -- "-${session}"

  wait "${session}" || true
  alive "$(cat "${agent}/pid")"
  [ "$(cat "${agent}/name")" = dsh ]
  [ "$(git -C "${wt}" rev-parse HEAD)" = "${head}" ]
  start_id="$(jq -r '.issues[0].body' "${OE_GITHUB}" | sed -n 's/.* start=\([0-9a-f]\{32\}\) -->$/\1/p')"
  store="${tmp}/shared-oe/.oe-logs/issue-5-${start_id}.sessions"
  grep -qF "root: '${store}'" "$(sed -n 4p "${agent}/args")"
  [ "$(cat "${agent}/prompt")" = "Read the SKILL.md at the path below and follow it with the brief below as its arguments.
${skills}/pr-verify/SKILL.md
repo o/r issue 5 sha ${head} base main worktree ${wt}" ]

  release_agent

  ended_as "${start_id}" exit:0
  [ ! -e "${wt}" ]
  [ -d "${store}" ]
}
