#!/usr/bin/env bats
# Tests for oe worktree.
#
# - Each test builds a bare origin and a shared checkout cloned from it, both under the test's temporary directory.
# - origin holds main and the Issue branch feat/issue-5, one commit ahead of main.
# - The shared checkout has a staged, an unstaged, and an untracked change, so any write to it shows.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

# Builds the origin and the clones once. Each test gets its own copy.
setup_file() {
  local base="${BATS_FILE_TMPDIR}/base"
  mkdir -p "${base}"
  base="$(cd "${base}" && pwd -P)"
  export GIT_CONFIG_GLOBAL="${base}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  git config --global user.name test
  git config --global user.email test@example.com
  git config --global init.defaultBranch main
  git config --global init.templateDir ""
  git init -q --bare "${base}/origin.git"
  git clone -q "${base}/origin.git" "${base}/seed" 2>/dev/null
  echo base >"${base}/seed/README"
  git -C "${base}/seed" add README
  git -C "${base}/seed" commit -q -m base
  git -C "${base}/seed" push -q origin main
  git -C "${base}/seed" switch -q -c feat/issue-5
  echo work >"${base}/seed/work"
  git -C "${base}/seed" add work
  git -C "${base}/seed" commit -q -m work
  git -C "${base}/seed" push -q origin feat/issue-5
  git clone -q "${base}/origin.git" "${base}/shared"
  echo staged >"${base}/shared/staged"
  git -C "${base}/shared" add staged
  echo edited >>"${base}/shared/README"
  echo untracked >"${base}/shared/untracked"
}

setup() {
  bats_require_minimum_version 1.5.0
  oe="${BATS_TEST_DIRNAME}/oe"
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  cp -R "${BATS_FILE_TMPDIR}/base/." "${tmp}/"
  export GIT_CONFIG_GLOBAL="${tmp}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  unset OE_WORKTREE_ROOT
  shared="${tmp}/shared"
  git -C "${shared}" remote set-url origin "${tmp}/origin.git"
  issue_head="$(git -C "${tmp}/seed" rev-parse feat/issue-5)"
  cd "${shared}" || return 1
}

# Prints the shared checkout's HEAD, index, and working tree, so two snapshots differ when any of them changed.
snapshot() {
  git -C "${shared}" symbolic-ref HEAD
  git -C "${shared}" rev-parse HEAD
  git -C "${shared}" ls-files --stage
  git -C "${shared}" status --porcelain=v1 --untracked-files=all
  git -C "${shared}" diff
  cat "${shared}/README" "${shared}/staged" "${shared}/untracked"
}

@test "an Issue worktree is made at the origin head outside the shared checkout, replaced with all unpushed work, and removed" {
  before="$(snapshot)"
  wt="${tmp}/shared-oe/issue-5"

  run --separate-stderr bash "${oe}" worktree add 5 --start-id 0123456789abcdef0123456789abcdef
  [ "${status}" -eq 0 ]
  [ "${output}" = "${wt}" ]
  [ "$(git -C "${wt}" rev-parse HEAD)" = "${issue_head}" ]
  [ "$(git -C "${wt}" branch --show-current)" = feat/issue-5 ]
  [ "$(git -C "${wt}" rev-parse --abbrev-ref '@{upstream}')" = origin/feat/issue-5 ]

  # A leftover Owner worktree gives way to an Owner's and to a Verifier's, which is detached.
  for option in "" --detach; do
    echo unpushed >"${wt}/unpushed"
    git -C "${wt}" add unpushed
    git -C "${wt}" commit -q -m unpushed
    echo dirty >"${wt}/dirty"
    # shellcheck disable=SC2086 # An empty option is no argument.
    run --separate-stderr bash "${oe}" worktree add 5 ${option}
    echo "add 5 ${option}: exit ${status}, ${stderr}"
    [ "${status}" -eq 0 ]
    [ "${output}" = "${wt}" ]
    [ "$(git -C "${wt}" rev-parse HEAD)" = "${issue_head}" ]
    [ -z "$(git -C "${wt}" status --porcelain --untracked-files=all)" ]
    [ "$(git -C "${wt}" branch --show-current)" = "$([ -n "${option}" ] || echo feat/issue-5)" ]
  done

  echo dirty >"${wt}/dirty"
  run --separate-stderr bash "${oe}" worktree remove 5
  [ "${status}" -eq 0 ]
  [ ! -e "${wt}" ]
  [ "$(git -C "${shared}" worktree list --porcelain | grep -c '^worktree ')" -eq 1 ]
  [ "$(snapshot)" = "${before}" ]
}

@test "an Issue whose branch is not on origin gets it created locally from the base for an Owner, and nothing for a Verifier or without origin" {
  before="$(snapshot)"

  run --separate-stderr bash "${oe}" worktree add 6 --detach
  [ "${status}" -eq 1 ]
  [ "${stderr}" != "${stderr#*feat/issue-6}" ]
  run --separate-stderr bash "${oe}" worktree add 6 --detached
  [ "${status}" -eq 2 ]
  git -C "${shared}" remote set-url origin "${tmp}/missing.git"
  run --separate-stderr bash "${oe}" worktree add 6
  [ "${status}" -eq 1 ]
  [ ! -e "${tmp}/shared-oe/issue-6" ]
  run -1 git -C "${shared}" rev-parse --verify --quiet refs/heads/feat/issue-6

  git -C "${shared}" remote set-url origin "${tmp}/origin.git"
  run --separate-stderr bash "${oe}" worktree add 6
  [ "${status}" -eq 0 ]
  [ "${output}" = "${tmp}/shared-oe/issue-6" ]
  [ "$(git -C "${output}" branch --show-current)" = feat/issue-6 ]
  [ "$(git -C "${output}" rev-parse HEAD)" = "$(git -C "${tmp}/seed" rev-parse main)" ]
  run -1 git -C "${tmp}/origin.git" rev-parse --verify --quiet refs/heads/feat/issue-6
  [ "$(snapshot)" = "${before}" ]
}

@test "a directory at the Issue worktree path that is not a worktree of this clone is left alone, with exit 3 because no retry changes it" {
  mkdir -p "${tmp}/shared-oe/issue-5"
  echo mine >"${tmp}/shared-oe/issue-5/notes"

  run --separate-stderr bash "${oe}" worktree add 5

  [ "${status}" -eq 3 ]
  case "${stderr}" in
  *"not a worktree"*) ;;
  *) return 1 ;;
  esac
  [ "$(cat "${tmp}/shared-oe/issue-5/notes")" = mine ]
}

@test "removing a manually created worktree of the same clone exits 3 and preserves it" {
  wt="${tmp}/shared-oe/issue-5"
  git worktree add -q -b feat/issue-5 "${wt}" origin/feat/issue-5
  echo mine >"${wt}/notes"

  run --separate-stderr bash "${oe}" worktree remove 5

  [ "${status}" -eq 3 ]
  [ "$(cat "${wt}/notes")" = mine ]
  [ "$(git -C "${wt}" branch --show-current)" = feat/issue-5 ]
}

@test "a dangling symlink at the Issue worktree path exits 3 and stays in place" {
  wt="${tmp}/shared-oe/issue-5"
  mkdir -p "${wt%/*}"
  ln -s "${tmp}/missing" "${wt}"

  run --separate-stderr bash "${oe}" worktree add 5

  [ "${status}" -eq 3 ]
  [ "$(readlink "${wt}")" = "${tmp}/missing" ]
}

@test "an Issue branch checked out in a worktree oe did not create exits 3, which no retry changes, and leaves that worktree alone" {
  git -C "${shared}" worktree add -q "${tmp}/mine" feat/issue-5

  run --separate-stderr bash "${oe}" worktree add 5

  [ "${status}" -eq 3 ]
  case "${stderr}" in
  *"${tmp}/mine"*) ;;
  *) return 1 ;;
  esac
  [ "$(git -C "${tmp}/mine" symbolic-ref HEAD)" = refs/heads/feat/issue-5 ]
  [ ! -e "${tmp}/shared-oe/issue-5" ]
}

@test "an Issue branch reserved by a paused rebase exits 3 and names the worktree" {
  mine="${tmp}/my worktree"
  git worktree add -q -b feat/issue-5 "${mine}" origin/feat/issue-5
  run git -C "${mine}" rebase --exec false main
  [ "${status}" -eq 1 ]
  [ -z "$(git -C "${mine}" branch --show-current)" ]

  run --separate-stderr bash "${oe}" worktree add 5

  [ "${status}" -eq 3 ]
  case "${stderr}" in
  *"${mine}"*) ;;
  *) return 1 ;;
  esac
  [ -z "$(git -C "${mine}" branch --show-current)" ]
  [ ! -e "${tmp}/shared-oe/issue-5" ]
}

@test "OE_WORKTREE_ROOT places the Issue worktree under it" {
  export OE_WORKTREE_ROOT="${tmp}/elsewhere"

  run --separate-stderr bash "${oe}" worktree add 5

  [ "${status}" -eq 0 ]
  [ "${output}" = "${tmp}/elsewhere/issue-5" ]
  [ "$(git -C "${output}" rev-parse HEAD)" = "${issue_head}" ]
}

@test "an Issue worktree whose directory was deleted by hand is created again" {
  git -C "${shared}" worktree add -q -b feat/issue-5 "${tmp}/shared-oe/issue-5" origin/feat/issue-5
  rm -rf "${tmp}/shared-oe/issue-5"

  run --separate-stderr bash "${oe}" worktree add 5

  [ "${status}" -eq 0 ]
  [ "$(git -C "${tmp}/shared-oe/issue-5" rev-parse HEAD)" = "${issue_head}" ]
}
