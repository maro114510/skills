#!/usr/bin/env bats
# Tests that the oe commands still fit each other: one Issue goes from its first Owner to the merge, on one GitHub state and one real git repository.
#
# - Each step takes what it needs from the step before: the command oe ready printed, the brief in the agent's prompt, and the files and
#   records the commands left. A step that repeated such a value as a literal would pass while the commands no longer agree on it.
# - What each command does alone is what its own suite covers.
# - testdata/fake-gh.sh stands in for gh, and testdata/flow-bin holds the harness. The agent itself does nothing: the test does its part.
# - The fake stamps every write of oe 08:00, so the clock of each step, OE_NOW, is set around that.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

load testdata/watch-helpers

setup_file() {
  # This lsof finds no process, so only the process group can stop the agent.
  mkdir "${BATS_FILE_TMPDIR}/no-lsof"
  ln -s "$(type -P true)" "${BATS_FILE_TMPDIR}/no-lsof/lsof"
  export GIT_CONFIG_GLOBAL="${BATS_FILE_TMPDIR}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  git config --global user.name test
  git config --global user.email test@example.com
  git config --global init.defaultBranch main
  git config --global skills.lang en
  # The Issue branch exists on origin, as after the first start of an Owner.
  git init -q --bare --template= "${BATS_FILE_TMPDIR}/clones/origin.git"
  git init -q --template= "${BATS_FILE_TMPDIR}/clones/shared"
  cd "${BATS_FILE_TMPDIR}/clones/shared" || return 1
  git commit -q --allow-empty -m base
  git remote add origin "${BATS_FILE_TMPDIR}/clones/origin.git"
  git push -q origin main main:feat/issue-5
}

setup() {
  bats_require_minimum_version 1.5.0
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  export PATH="${BATS_TEST_DIRNAME}/testdata/flow-bin:${BATS_FILE_TMPDIR}/no-lsof:${BATS_TEST_DIRNAME}/testdata/path:${PATH}"
  export XDG_CACHE_HOME="${tmp}/cache" OE_STATE_DIR="${tmp}/state" OE_GITHUB="${tmp}/github.json"
  unset OE_WORKTREE_ROOT OE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID OPENCODE OPENCODE_SESSION_ID
  unset OE_KILL_GRACE OE_END_RETRY_WINDOW OE_END_RETRY_INTERVAL OE_START_WAIT
  export CLAUDECODE=1 FAKE_AGENT_MODE=release FAKE_AGENT_DIR="${tmp}/agent"
  agent="${FAKE_AGENT_DIR}"
  # A sleep the watcher leaves behind keeps bats waiting under bash 3.2, so its reads of the clock are a second apart.
  export OE_WATCH_INTERVAL=1
  # The watcher reads the real clock and counts its limit from OE_NOW, so the limit ends 2 hours from now.
  export OE_AGENT_LIMIT=$(($(date -u +%s) - 1800000000 + 7200))
  cp -R "${BATS_FILE_TMPDIR}/clones/." "${tmp}/"
  cd "${tmp}/shared" || return 1
  git remote set-url origin "${tmp}/origin.git"
  echo '{"issues": [{"number": 5, "branch": true, "body": "Do it."}]}' >"${OE_GITHUB}"
}

teardown() {
  stop_watchers
}

# at HH:MM: sets the clock of the next commands to that time on 2027-01-15.
at() {
  OE_NOW="$(jq -nr --arg t "$1" '"2027-01-15T\($t):00Z" | fromdateiso8601')"
  export OE_NOW
}

# ready_says <action>: reads the next action of the Issue into reason and command, and fails when it is another one.
ready_says() {
  local action
  run --separate-stderr bash "${BATS_TEST_DIRNAME}/oe" ready o/r 1
  # A tab is white space to read, which would join the fields around an empty one.
  IFS='|' read -r _ action reason command _ <<<"$(printf '%s' "${output}" | tr '\t' '|')"
  [ "${status}" -eq 0 ] && [ "${action}" = "$1" ] || {
    echo "oe ready exits ${status}, wanted $1: ${output} ${stderr}"
    return 1
  }
}

# start_agent: runs the command oe ready printed, as the session does, and waits until the agent has its prompt.
start_agent() {
  rm -rf "${agent}"
  eval "${command}" && eventually 10 test -f "${agent}/pid"
}

# brief <name>: the value that follows <name> in the brief of the running agent.
brief() {
  tail -n 1 "${agent}/prompt" | awk -v name="$1" '{ for (i = 1; i < NF; i++) if ($i == name) { print $(i + 1); exit } }'
}

# as_agent <subcommand> [<argument>...]: runs an oe command the way the agent's SKILL.md says, from its worktree and for its Issue.
as_agent() {
  local subcommand="$1"
  shift
  (cd "$(brief worktree)" && bash "${BATS_TEST_DIRNAME}/oe" "${subcommand}" "$(brief repo)" "$(brief issue)" "$@")
}

# agent_ends: lets the agent exit and waits until its watcher has recorded the end and removed the worktree.
agent_ends() {
  local worktree
  worktree="$(brief worktree)"
  touch "${agent}/release"
  eventually 10 watcher_done "$(brief issue)" && [ ! -e "${worktree}" ]
}

# owner_pushes HH:MM: does an Owner's work in its worktree: a commit, a push of the branch it is on, and a draft PR with passed checks.
owner_pushes() {
  local worktree branch
  worktree="$(brief worktree)"
  echo "$1" >>"${worktree}/work" && git -C "${worktree}" add work && git -C "${worktree}" commit -q -m work || return 1
  branch="$(git -C "${worktree}" branch --show-current)"
  git -C "${worktree}" push -q origin "${branch}" || return 1
  jq --arg branch "${branch}" --arg sha "$(git -C "${tmp}/origin.git" rev-parse "${branch}")" --arg at "$1" '
    .issues |= map(if "feat/issue-\(.number)" == $branch then
      .pull_requests = [{number: 50, draft: true, opened: $at, head_sha: $sha, checks: {test: "success"}}] else . end)' \
    "${OE_GITHUB}" >"${tmp}/pushed.json" && mv "${tmp}/pushed.json" "${OE_GITHUB}"
}

@test "an Issue goes from its first Owner through a Verifier to the merge on what each command leaves for the next" {
  at 07:30
  ready_says start-owner
  start_agent
  [[ "$(tail -n 1 "${agent}/prompt")" == *" reason ${reason}" ]] || false
  owner_pushes 07:40
  agent_ends

  at 07:50
  ready_says start-verifier
  start_agent
  [ "$(git -C "$(brief worktree)" rev-parse HEAD)" = "$(git -C "${tmp}/origin.git" rev-parse feat/issue-5)" ]
  as_agent verdict "$(brief sha)" success <<<'- It works -> [behavior] ran it; observed the result'
  agent_ends

  at 08:03
  ready_says wait-merge
}

@test "an Owner's question waits for the person, and the answer starts the next Owner with the decision in the Issue" {
  at 07:30
  ready_says start-owner
  start_agent
  as_agent question <"${BATS_TEST_DIRNAME}/testdata/question-en.txt"
  agent_ends

  at 08:03
  ready_says wait-answer
  [[ "${command}" == *"<reply>" ]] || false
  eval "${command%<reply>}'Take the second one'"

  ready_says start-owner
  start_agent
  jq -r '.issues[0].body' "${OE_GITHUB}" | grep -F 'Take the second one'
  at 08:04
  ready_says wait-agent
}
