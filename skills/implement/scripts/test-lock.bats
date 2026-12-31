#!/usr/bin/env bats
# Tests for lock.sh, against a throwaway repo whose origin is a local bare repo, with testdata/fake-gh.sh as gh.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

# Builds what each test copies: a clone, its bare origin with main and, in taken, feat/issue-7 at the head of main as a person's earlier
# run or oe would have left it, and GitHub's answers. The clone names its origin by a relative path, so a copy uses its own.
setup_file() {
  # The developer's own git config and hooks must not reach the repositories built here.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS GH_REPO
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GH_HOST=github.com files="${BATS_FILE_TMPDIR}"
  mkdir -p "${files}/bin" "${files}/free/gh"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-gh.sh" "${files}/bin/gh"
  git init -q --template= -b main "${files}/free/repo"
  cd "${files}/free/repo" || return 1
  git commit -q --allow-empty -m init
  head="$(git rev-parse HEAD)"
  export head
  git clone -q --bare --template= . ../origin.git
  git remote add origin ../origin.git
  echo '[]' >../gh/pulls.1.json
  echo '[]' >../gh/forks.json
  echo '{"state":"open"}' >../gh/issue.json
  cp -R "${files}/free" "${files}/taken"
  git -C "${files}/taken/origin.git" branch feat/issue-7 main
}

setup() {
  target="${BATS_TEST_DIRNAME}/lock.sh"
  work="${BATS_TEST_TMPDIR}"
  origin="${work}/origin.git"
  export FAKE_GH_DIR="${work}/gh" PATH="${files}/bin:${PATH}"
}

teardown() {
  if [ -e "${FAKE_GH_DIR}/violations" ]; then
    echo "lock.sh made GraphQL-backed calls while REST answered:" >&2
    cat "${FAKE_GH_DIR}/violations" >&2
    return 1
  fi
}

# in_clone <free|taken>: enters a copy of the clone whose origin has no feat/issue-7, or has it.
in_clone() {
  cp -R "${files}/$1/." "${work}/"
  cd "${work}/repo" || return 1
}

# The branch's closed pull requests on a page: pulls <page> <merged|closed> <head SHA>.
pulls() {
  local merged_at=null
  [ "$2" = closed ] || merged_at='"2026-12-01T00:00:00Z"'
  printf '[{"head":{"sha":"%s"},"merged_at":%s}]\n' "$3" "${merged_at}" >"${FAKE_GH_DIR}/pulls.$1.json"
}
other_head=1111111111111111111111111111111111111111

# Makes a file of FAKE_GH_DIR exist, such as exhausted.rest.
gh_state() {
  : >"${FAKE_GH_DIR}/$1"
}

issue_closed() {
  echo '{"state":"closed"}' >"${FAKE_GH_DIR}/issue.json"
}

origin_head_of() {
  git -C "${origin}" rev-parse "refs/heads/$1"
}

# locks <exit>: runs lock.sh for Issue 7 on main and fails unless it exits with the code.
locks() {
  run bash "${target}" 7 main
  [ "${status}" -eq "$1" ] || {
    printf 'exit %s, wanted %s: %s\n' "${status}" "$1" "${output}"
    return 1
  }
}

# --- taking the Lock ---

@test "creates the Issue branch that oe names at the base head, and a second run returns Busy naming it" {
  local prefix
  in_clone free
  prefix="$(sed -n 's/^branch_prefix=//p' "${BATS_TEST_DIRNAME}/../../orchestrate-epic/scripts/oe-config.sh")"
  [ "${prefix}" = "feat/issue-" ]

  locks 0

  [ "${output}" = "locked	${prefix}7" ]
  [ "$(origin_head_of feat/issue-7)" = "${head}" ]

  # The branch still sits at the base head, and no worktree on this host holds it.
  locks 20

  [ "${output}" = "branch=feat/issue-7" ]
}

@test "returns Busy when another run creates the branch at the same head after this run read it as absent" {
  in_clone free
  mkdir "${work}/bin"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-git-raced.sh" "${work}/bin/git"
  REAL_GIT="$(command -v git)"
  export REAL_GIT RACED="${work}/raced" PATH="${work}/bin:${PATH}"

  locks 20

  [ -e "${RACED}" ]
  [ "${output}" = "branch=feat/issue-7" ]
}

@test "leaves the existing branch where it was and names the worktree holding it on this host when Busy" {
  local ahead
  in_clone free
  git worktree add -q "${work}/wt" -b feat/issue-7
  git -C "${work}/wt" commit -q --allow-empty -m ahead
  git push -q origin feat/issue-7
  ahead="$(git rev-parse feat/issue-7)"

  locks 20

  [ "${output}" = "branch=feat/issue-7
worktree=$(cd "${work}/wt" && pwd -P)" ]
  [ "$(origin_head_of feat/issue-7)" = "${ahead}" ]
}

@test "an invalid Issue number, a base that is not on origin, and an unreachable origin exit 2 and create nothing" {
  in_clone free
  run bash "${target}" 0 main
  [ "${status}" -eq 2 ]
  run bash "${target}" abc main
  [ "${status}" -eq 2 ]
  run bash "${target}" 7 nope
  [ "${status}" -eq 2 ]
  git remote set-url origin ../missing.git
  locks 2
  [ -z "$(git -C "${origin}" for-each-ref refs/heads/feat)" ]
}

# --- whether the existing branch is merged, through REST ---

@test "returns the merged signal when the branch's pull request, listed on a later page, merged and the Issue is open" {
  in_clone taken
  pulls 1 closed "${other_head}"
  pulls 2 merged "${head}"
  gh_state exhausted.graphql

  locks 10

  [ "${output}" = "branch=feat/issue-7" ]
}

@test "returns Busy for a merged branch whose Issue is closed, a pull request closed without merging, and a recreated branch" {
  in_clone taken
  gh_state exhausted.graphql
  pulls 1 merged "${head}"
  issue_closed
  locks 20
  echo '{"state":"open"}' >"${FAKE_GH_DIR}/issue.json"
  pulls 1 closed "${head}"
  locks 20
  # An earlier merged pull request had the same branch name.
  pulls 1 merged "${other_head}"
  locks 20
}

@test "uses the Enterprise repository host for both REST reads when GitHub.com is the CLI default" {
  in_clone taken
  pulls 1 merged "${head}"

  GH_REPO=github.example.invalid/acme/widgets locks 10
}

@test "a REST read that fails for a reason other than the rate limit exits 2 and tries no GraphQL" {
  in_clone taken
  pulls 1 merged "${head}"
  gh_state fail.issue
  locks 2
  gh_state fail.pulls
  locks 2
}

# --- the same through GraphQL, when the REST rate limit is spent ---

@test "returns the merged signal through GraphQL, also from a later page of an Enterprise repository" {
  in_clone taken
  gh_state exhausted.rest
  printf '{"head":{"sha":"%s"},"merged_at":"2026-12-01T00:00:00Z"}' "${other_head}" | jq -c '. as $pull | [range(100) | $pull]' >"${FAKE_GH_DIR}/pulls.1.json"
  pulls 2 merged "${head}"

  GH_REPO=github.example.invalid/acme/widgets locks 10

  [ "${output}" = "branch=feat/issue-7" ]
}

@test "returns Busy through GraphQL for a closed Issue, a recreated branch, and a fork's pull request of the same branch name" {
  in_clone taken
  gh_state exhausted.rest
  pulls 1 merged "${head}"
  issue_closed
  locks 20
  echo '{"state":"open"}' >"${FAKE_GH_DIR}/issue.json"
  pulls 1 merged "${other_head}"
  locks 20
  echo '[]' >"${FAKE_GH_DIR}/pulls.1.json"
  printf '[{"head":{"sha":"%s"},"merged_at":"2026-12-01T00:00:00Z"}]\n' "${head}" >"${FAKE_GH_DIR}/forks.json"
  locks 20
}

@test "reads the Issue through GraphQL when only its REST read hits the rate limit, and exits 2 once GraphQL is spent too" {
  in_clone taken
  pulls 1 merged "${head}"
  gh_state exhausted.rest.issue
  locks 10
  gh_state exhausted.graphql
  locks 2
  # Both limits are spent from the first read on.
  gh_state exhausted.rest
  locks 2
}
