#!/usr/bin/env bash
# oe worktree
#
# Creates or removes the worktree an agent works in for one Issue, outside the shared checkout.
# It never switches, pulls, or writes the shared checkout's HEAD, index, or working tree.
#
# Usage
#
#   oe worktree add <issue-number> [--detach] [--start-id <id>]
#   oe worktree remove <issue-number> [--start-id <id>]
#
# - Run it from the shared checkout or any worktree of the same clone.
# - The worktree lives at <root>/issue-<number>, where <root> is what worktree_root in oe-config.sh prints.
#
# | Subcommand | Does |
# |---|---|
# | add | Fetches the Issue branch from origin and checks it out in a fresh worktree tracking it, then prints the path. When origin has no Issue branch, it creates the branch locally from origin's default branch, and the Owner's first push creates it on origin |
# | add --detach | Fetches the Issue branch the same way and checks out its head detached, for a Verifier, then prints the path |
# | remove | Removes the worktree and the local Issue branch, discarding unpushed work |
#
# - add replaces a leftover worktree at the path, so a fresh agent starts from what origin holds.
# - Only a worktree of this clone is ever replaced or removed; any other directory at the path stays.
# - With --start-id, add marks the new worktree and remove checks the mark before removing it.
#   Once that worktree is gone, retries can finish deleting its branch until another add takes over.
# - A per-Issue file lock covers replacement and removal, including the ownership check.
#
# Exit codes
#
# | Code | Meaning |
# |---|---|
# | 0 | Done |
# | 1 | Git failed, or the branch is not on origin for add --detach |
# | 2 | The arguments are invalid, or this is not a Git repository |
# | 3 | The path holds something oe did not create, a worktree oe did not create has the Issue branch checked out for add, or the checked-out tree cannot act as the Bot, as with submodules; each stays until a person changes it |
# | 4 | The worktree or pending branch cleanup no longer belongs to the requested start |
set -uo pipefail

# A repository selected by the caller's environment must never reach these commands.
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_PREFIX

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-bot.sh"

usage() {
  echo "$1" >&2
  echo "Usage: oe worktree add <issue-number> [--detach] [--start-id <id>]" >&2
  echo "       oe worktree remove <issue-number> [--start-id <id>]" >&2
  exit 2
}

fail() {
  echo "oe worktree: $1" >&2
  exit 1
}

[[ $# -ge 2 ]] || usage "Expected add|remove <issue-number>"
[[ "$1" == add || "$1" == remove ]] || usage "Unknown subcommand: $1"
[[ "$2" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Issue number: $2"
cmd="$1"
n="$2"
detach=0
start_id=""
shift 2
if [[ "${cmd}" == add && "${1:-}" == --detach ]]; then
  detach=1
  shift
fi
if [[ "${1:-}" == --start-id ]]; then
  [[ "${2:-}" =~ ^[0-9a-f]{32}$ ]] || usage "Expected a 32-digit hexadecimal start ID"
  start_id="$2"
  shift 2
fi
[[ $# -eq 0 ]] || usage "Unknown option: $1"
branch="${branch_prefix}${n}"
branch_ref="refs/heads/${branch}"

common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || usage "Not inside a Git repository"
root="$(worktree_root)" || fail "cannot find the main checkout"
[[ "${root}" == /* ]] || usage "OE_WORKTREE_ROOT must be an absolute path"
wt="${root}/issue-${n}"
cleanup="${common}/oe-worktree-${n}.cleanup"

lock_worktree() {
  exec 9>"${common}/oe-worktree-${n}.lock" || fail "cannot open the lock for Issue #${n}"
  if command -v flock >/dev/null; then
    flock -x 9 || fail "cannot lock the worktree for Issue #${n}"
  else
    # Perl can lock the same inherited descriptor on systems without the flock command.
    perl -MFcntl=:flock -e 'flock STDIN, LOCK_EX or die "flock: $!\n"' <&9 ||
      fail "cannot lock the worktree for Issue #${n}"
  fi
}

# Succeeds when $wt is the top of a worktree of this clone, not just a directory that happens to sit there.
is_our_worktree() {
  local top there
  top="$(git -C "${wt}" rev-parse --show-toplevel 2>/dev/null)" || return 1
  there="$(git -C "${wt}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  [[ "$(cd "${top}" && pwd -P)" == "$(cd "${wt}" && pwd -P)" ]] &&
    [[ "$(cd "${there}" && pwd -P)" == "$(cd "${common}" && pwd -P)" ]]
}

# Removes the worktree at $wt when there is one, and fails on anything else there.
# Pruning first drops the registration of a worktree whose directory is gone, which would block the path and the branch.
remove_worktree() {
  git worktree prune || fail "cannot prune deleted worktrees"
  [[ -e "${wt}" ]] || return 0
  is_our_worktree || {
    echo "oe worktree: ${wt} is not a worktree of this clone, so it stays" >&2
    exit 3
  }
  git worktree remove --force "${wt}" || fail "cannot remove ${wt}"
}

if [[ "${cmd}" == remove ]]; then
  lock_worktree
  if [[ -n "${start_id}" ]]; then
    if [[ -e "${wt}" || -L "${wt}" ]]; then
      if ! is_our_worktree ||
        ! worktree_gitdir="$(git -C "${wt}" rev-parse --absolute-git-dir)" ||
        [[ ! -f "${worktree_gitdir}/oe-start-id" || "$(<"${worktree_gitdir}/oe-start-id")" != "${start_id}" ]]; then
        echo "oe worktree: ${wt} does not belong to start ${start_id}" >&2
        exit 4
      fi
      # Git removes the start ID along with the worktree. Save the branch tip before that happens.
      expected_head="$(git show-ref --verify --hash "${branch_ref}" 2>/dev/null)" || expected_head=""
      printf '%s %s\n' "${start_id}" "${expected_head}" >"${cleanup}" ||
        fail "cannot record branch cleanup for Issue #${n}"
    else
      [[ -f "${cleanup}" ]] || exit 0
      read -r cleanup_id expected_head <"${cleanup}" || fail "cannot read branch cleanup for Issue #${n}"
      if [[ "${cleanup_id}" != "${start_id}" ]]; then
        echo "oe worktree: pending branch cleanup does not belong to start ${start_id}" >&2
        exit 4
      fi
    fi
  fi
  remove_worktree
  if branch_head="$(git show-ref --verify --hash "${branch_ref}" 2>/dev/null)"; then
    if [[ -n "${start_id}" && "${branch_head}" != "${expected_head}" ]]; then
      echo "oe worktree: ${branch} moved since cleanup started, so it stays" >&2
      exit 4
    fi
    git branch --quiet -D "${branch}" || fail "removed ${wt}, but cannot delete the local branch ${branch}"
  fi
  rm -f "${cleanup}" || fail "cannot clear branch cleanup for Issue #${n}"
  exit 0
fi

tracking="refs/remotes/origin/${branch}"
# A clone that opted in but cannot act as the Bot refuses here, before a fetch could use the
# person's credential.
bot_config_ready || exit 1
# ls-remote exits 2 only when origin answered and holds no such branch, so a failed read is never taken for a missing branch.
bot_git ls-remote --quiet --exit-code --heads origin "refs/heads/${branch}" >/dev/null
case $? in
0) start="origin/${branch}" ;;
2)
  ((! detach)) || fail "${branch} is not on origin, so there is no head to check out"
  base="$(bot_git ls-remote --quiet --symref origin HEAD | sed -n 's|^ref: refs/heads/\([^	]*\)	HEAD$|\1|p')"
  [[ -n "${base}" ]] || fail "cannot read the default branch of origin"
  tracking="refs/remotes/origin/${base}"
  start=""
  ;;
*) fail "cannot read ${branch} on origin" ;;
esac
fetched="${tracking#refs/remotes/origin/}"
bot_git fetch --quiet origin "+refs/heads/${fetched}:${tracking}" || fail "cannot fetch ${fetched} from origin"
git rev-parse --verify --quiet "${tracking}^{commit}" >/dev/null || fail "cannot read the fetched ${fetched}"

lock_worktree
remove_worktree
# Git refuses a branch another worktree has checked out, and oe's own one is gone by now, so the one that holds it is a person's.
if ((detach == 0)) && grep -qxF "branch ${branch_ref}" < <(git worktree list --porcelain); then
  echo "oe worktree: ${branch} is checked out in a worktree oe did not create, so it stays" >&2
  exit 3
fi
rm -f "${cleanup}" || fail "cannot clear branch cleanup for Issue #${n}"
mkdir -p "${root}" || fail "cannot create ${root}"
if ((detach)); then
  git worktree add --quiet --detach "${wt}" "${tracking}" || fail "cannot create ${wt} at the head of ${branch}"
elif [[ -n "${start}" ]]; then
  git worktree add --quiet --track -B "${branch}" "${wt}" "${start}" ||
    fail "cannot create ${wt} on ${branch}"
else
  git worktree add --quiet --no-track -B "${branch}" "${wt}" "${tracking}" ||
    fail "cannot create ${wt} on ${branch} from ${fetched}"
fi
if [[ -n "${start_id}" ]] && {
  ! worktree_gitdir="$(git -C "${wt}" rev-parse --absolute-git-dir)" ||
  ! printf '%s\n' "${start_id}" >"${worktree_gitdir}/oe-start-id"
}; then
  remove_worktree
  fail "cannot record the start ID of ${wt}"
fi
# The Issue branch can bring settings the shared checkout lacks, such as submodules, which every retry would check out again.
bot_config_ready "${wt}" || {
  git worktree remove --force "${wt}" >/dev/null 2>&1 || true
  echo "oe worktree: ${wt} cannot act as the Bot" >&2
  exit 3
}
bot_identity_apply "${wt}" || {
  git worktree remove --force "${wt}" >/dev/null 2>&1 || true
  fail "cannot apply the Bot identity to ${wt}"
}
printf '%s\n' "${wt}"
