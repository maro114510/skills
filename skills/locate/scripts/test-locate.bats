#!/usr/bin/env bats
# Tests for locate.sh against a local repository with real worktrees. GitHub is faked:
# testdata/fake-gh.sh is gh, and LOCATE_PR_STATE points at testdata/fake-pr-state.sh, which prints pr-state.sh's normalized JSON.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup_file() {
  # The developer's own git config and hooks must not reach the repositories built here.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_PREFIX
  mkdir "${BATS_FILE_TMPDIR}/bin"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-gh.sh" "${BATS_FILE_TMPDIR}/bin/gh"
  export PATH="${BATS_FILE_TMPDIR}/bin:${PATH}" LOCATE_PR_STATE="${BATS_TEST_DIRNAME}/testdata/fake-pr-state.sh"
  git init -q --template= -b main "${BATS_FILE_TMPDIR}/repo"
  git -C "${BATS_FILE_TMPDIR}/repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m base
  git -C "${BATS_FILE_TMPDIR}/repo" remote add origin https://github.com/o/r.git
}

setup() {
  target="${BATS_TEST_DIRNAME}/locate.sh"
  repo="${BATS_TEST_TMPDIR}/repo"
  cp -R "${BATS_FILE_TMPDIR}/repo" "${repo}"
  cd "${repo}" || return 1
  export FAKE_GH="${BATS_TEST_TMPDIR}"
}

# Checks out branch $1 in a new worktree at $2, a directory name that need not match the branch.
worktree_on() {
  git -C "${repo}" worktree add -q -b "$1" "$2"
}

# Pull request 7 of o/r is in state $1 with head branch $2, from a fork when $3 is true. One review thread is unresolved and one
# resolved; one check failed, one waits for a required action, one passed, and one is still running.
pr_state() {
  cat >"${FAKE_GH}/pr.json" <<JSON
{"repo":"o/r","number":7,"url":"https://github.com/o/r/pull/7","state":"$1","isDraft":false,
 "isCrossRepository":${3:-false},"baseRef":"main","headRef":"$2","head":"aaa",
 "threads":[{"id":"T1","isResolved":false},{"id":"T2","isResolved":true}],
 "checks":[{"name":"lint","status":"failed","url":"https://ci/lint"},{"name":"deploy","status":"action","url":"https://ci/deploy"},
   {"name":"test","status":"pass","url":"https://ci/test"},
   {"name":"build","status":"pending","url":"https://ci/build"}]}
JSON
}

# Issue 9 of o/r is in state $1, linked on GitHub to the branches that follow, one per argument.
issue_gh() {
  local state="$1" b
  shift
  : >"${FAKE_GH}/linked"
  for b in "$@"; do
    printf '%s\thttps://github.com/o/r/tree/%s\n' "${b}" "${b}" >>"${FAKE_GH}/linked"
  done
  printf '{"state":"%s","stateReason":"","url":"https://github.com/o/r/issues/9"}\n' "${state}" >"${FAKE_GH}/issue.json"
}

# Adds branch $1 of the fork fork/r to the branches GitHub links to Issue 9. Call it after issue_gh.
link_fork_branch() {
  printf '%s\thttps://github.com/fork/r/tree/%s\n' "$1" "$1" >>"${FAKE_GH}/linked"
}

# holds <filter> <wanted> [<filter> <wanted>]...: fails unless each jq filter on the output gives the text wanted. One jq reads them all,
# and a filter that gives no value, or two, shifts the lines and fails too.
holds() {
  local filter="" want="" got newline=$'\n'
  while [ $# -gt 0 ]; do
    filter="${filter:+${filter}, }(($1) | tostring)"
    want="${want:+${want}${newline}}$2"
    shift 2
  done
  got="$(jq -r "${filter}" <<<"${output}")"
  [ "${got}" = "${want}" ] || {
    printf 'wanted:\n%s\ngot:\n%s\noutput: %s\n' "${want}" "${got}" "${output}"
    return 1
  }
}

expect() {
  if [ "$1" != "$2" ]; then
    echo "expected [$2], got [$1]; output: ${output}" >&2
    return 1
  fi
}

canonical() {
  (cd "$1" && pwd -P)
}

@test "a PR whose head branch is checked out in one worktree resolves to that worktree and branch" {
  worktree_on feat/x "${BATS_TEST_TMPDIR}/elsewhere"
  pr_state OPEN feat/x
  run bash "${target}" https://github.com/o/r/pull/7
  expect "${status}" 0
  holds .kind pr \
    .match one \
    '.worktrees' "[{\"path\":\"$(canonical "${BATS_TEST_TMPDIR}/elsewhere")\",\"branch\":\"feat/x\"}]" \
    '.branches' '["feat/x"]'
}

@test "a PR whose head branch is checked out in two worktrees reports both as candidates" {
  worktree_on feat/x "${BATS_TEST_TMPDIR}/first"
  git -C "${repo}" worktree add -q --force "${BATS_TEST_TMPDIR}/second" feat/x
  pr_state OPEN feat/x
  run bash "${target}" https://github.com/o/r/pull/7
  expect "${status}" 0
  holds .match many \
    '[.worktrees[].path]' "[\"$(canonical "${BATS_TEST_TMPDIR}/first")\",\"$(canonical "${BATS_TEST_TMPDIR}/second")\"]"
}

@test "a PR whose head branch is 1.10 does not match a worktree on branch 1.1, which is the same number" {
  worktree_on 1.1 "${BATS_TEST_TMPDIR}/wt"
  pr_state OPEN 1.10
  run bash "${target}" https://github.com/o/r/pull/7
  expect "${status}" 0
  holds .match none \
    .worktrees '[]' \
    .branches '["1.10"]'
}

@test "a merged PR reports its state as MERGED" {
  worktree_on feat/x "${BATS_TEST_TMPDIR}/wt"
  pr_state MERGED feat/x
  run bash "${target}" https://github.com/o/r/pull/7
  expect "${status}" 0
  holds .state MERGED
}

@test "a PR reports its unresolved thread count, failing checks, and pending check count" {
  pr_state OPEN feat/x
  run bash "${target}" https://github.com/o/r/pull/7
  expect "${status}" 0
  holds .unresolvedThreads 1 \
    .failingChecks '[{"name":"lint","url":"https://ci/lint"},{"name":"deploy","url":"https://ci/deploy"}]' \
    .pendingChecks 1
}

@test "a PR whose head branch has no worktree reports no match and still names the branch" {
  pr_state OPEN feat/x
  run bash "${target}" https://github.com/o/r/pull/7
  expect "${status}" 0
  holds .match none \
    .worktrees '[]' \
    .branches '["feat/x"]'
}

@test "an Issue with two linked branches checked out in two worktrees reports both as candidates" {
  worktree_on feat/issue-9-a "${BATS_TEST_TMPDIR}/a"
  worktree_on feat/issue-9-a-2 "${BATS_TEST_TMPDIR}/b"
  issue_gh OPEN feat/issue-9-a feat/issue-9-a-2
  run bash "${target}" https://github.com/o/r/issues/9
  expect "${status}" 0
  holds .kind issue \
    .state OPEN \
    .match many \
    '[.worktrees[].branch]' '["feat/issue-9-a","feat/issue-9-a-2"]'
}

@test "an Issue ignores a worktree branch that carries issue-<N> but that GitHub does not link" {
  worktree_on feat/issue-9 "${BATS_TEST_TMPDIR}/unlinked"
  issue_gh OPEN
  run bash "${target}" https://github.com/o/r/issues/9
  expect "${status}" 0
  holds .match none \
    .branches '[]'
}

@test "a PR from a fork matches no worktree, even one on a local branch of the same name" {
  worktree_on feat/x "${BATS_TEST_TMPDIR}/same-name"
  pr_state OPEN feat/x true
  run bash "${target}" https://github.com/o/r/pull/7
  expect "${status}" 0
  holds .isCrossRepository true \
    .match none \
    .worktrees '[]'
}

@test "an Issue ignores a linked branch that lives in a fork, even with a same-named local worktree" {
  worktree_on feat/issue-9-a "${BATS_TEST_TMPDIR}/same-name"
  issue_gh OPEN
  link_fork_branch feat/issue-9-a
  run bash "${target}" https://github.com/o/r/issues/9
  expect "${status}" 0
  holds .match none \
    .branches '[]'
}

@test "a URL for a repository other than this clone's origin exits 3" {
  pr_state OPEN feat/x
  run bash "${target}" https://github.com/other/r/pull/7
  expect "${status}" 3
}

@test "an origin in SSH form with a differently cased owner still matches the URL" {
  git -C "${repo}" remote set-url origin git@github.com:O/R.git
  pr_state OPEN feat/x
  run bash "${target}" https://github.com/o/r/pull/7
  expect "${status}" 0
  holds .number 7
}

@test "an argument that is not a pull request or Issue URL exits 2" {
  run bash "${target}" https://github.com/o/r/commit/abc
  expect "${status}" 2
}

@test "a GitHub read that fails exits 1" {
  run bash "${target}" https://github.com/o/r/pull/7
  expect "${status}" 1
}
