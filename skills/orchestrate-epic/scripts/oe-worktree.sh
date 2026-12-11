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
# - Only a worktree marked by oe in this clone is ever replaced or removed. Manual worktrees and other paths stay.
# - add records the start ID (empty for a direct add). With --start-id, remove requires a matching ID.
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
# | 3 | The path holds something oe did not create, another worktree holds the Issue branch for add, or Bot settings refuse; each stays until a person changes it |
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

# Prints the Git directory of a worktree that oe created in this clone.
owned_worktree_gitdir() {
  local top there gitdir
  [[ ! -L "${wt}" && -f "${wt}/.git" ]] || return 1
  top="$(git -C "${wt}" rev-parse --show-toplevel 2>/dev/null)" || return 1
  there="$(git -C "${wt}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  [[ "$(cd "${top}" && pwd -P)" == "$(cd "${wt}" && pwd -P)" &&
    "$(cd "${there}" && pwd -P)" == "$(cd "${common}" && pwd -P)" ]] || return 1
  gitdir="$(git -C "${wt}" rev-parse --absolute-git-dir)" || return 1
  [[ -f "${gitdir}/oe-start-id" ]] || return 1
  printf '%s\n' "${gitdir}"
}

# Removes the worktree at $wt when there is one, and fails on anything else there.
# Pruning first drops the registration of a worktree whose directory is gone, which would block the path and the branch.
remove_worktree() {
  git worktree prune || fail "cannot prune deleted worktrees"
  [[ -e "${wt}" || -L "${wt}" ]] || return 0
  owned_worktree_gitdir >/dev/null || {
    echo "oe worktree: ${wt} is not a worktree created by oe in this clone, so it stays" >&2
    exit 3
  }
  git worktree remove --force "${wt}" || fail "cannot remove ${wt}"
}

if [[ "${cmd}" == remove ]]; then
  lock_worktree
  if [[ -n "${start_id}" ]]; then
    if [[ -e "${wt}" || -L "${wt}" ]]; then
      if ! worktree_gitdir="$(owned_worktree_gitdir)" ||
        [[ "$(<"${worktree_gitdir}/oe-start-id")" != "${start_id}" ]]; then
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
bot_config_ready || exit 3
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
mkdir -p "${root}" || fail "cannot create ${root}"
if ((detach)); then
  git worktree add --quiet --detach "${wt}" "${tracking}" || fail "cannot create ${wt} at the head of ${branch}"
else
  track=--no-track
  [[ -z "${start}" ]] || track=--track
  # Git detects branch reservations even when worktree list reports a detached HEAD during rebase.
  if ! message="$(LC_ALL=C git worktree add --quiet "${track}" -B "${branch}" "${wt}" "${start:-${tracking}}" 2>&1)"; then
    printf '%s\n' "${message}" >&2
    case "${message}" in
    "fatal: '${branch}' is already used by worktree at "* | "fatal: '${branch}' is already checked out at "*) exit 3 ;;
    esac
    fail "cannot create ${wt} on ${branch}"
  fi
  [[ -z "${message}" ]] || printf '%s\n' "${message}" >&2
fi
if ! worktree_gitdir="$(git -C "${wt}" rev-parse --absolute-git-dir)" ||
  ! printf '%s\n' "${start_id}" >"${worktree_gitdir}/oe-start-id"; then
  git worktree remove --force "${wt}" >/dev/null 2>&1 || true
  fail "cannot record the start ID of ${wt}"
fi
rm -f "${cleanup}" || {
  remove_worktree
  fail "cannot clear branch cleanup for Issue #${n}"
}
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
