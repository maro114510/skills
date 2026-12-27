#!/usr/bin/env bash
# oe brief
#
# Builds the brief that orchestrate-epic hands to an Owner or a Verifier, so the orchestrator never assembles one by hand.
#
# Usage
#
#   oe brief owner <owner/repo> <issue-number> <worktree> [<reason>]
#   oe brief verifier <owner/repo> <issue-number> <worktree>
#
# - <worktree> is the path oe worktree add printed: the Issue branch for an Owner, its head detached for a Verifier.
# - <reason> is the reason oe ready gave for starting the Owner.
#
# | Role | Checks | Prints |
# |---|---|---|
# | owner | The worktree is on the Issue branch | repo, issue, base, worktree, and the reason |
# | verifier | The worktree HEAD is detached at the head of the Issue branch's open PR | repo, issue, sha, base, worktree |
#
# - It writes nothing to GitHub. A status on the head would hold a merge gate that waits for every status until the Verifier ends.
# - The brief is one line, as pr-owner and pr-verify read it.
#
# Exit codes
#
# | Code | Meaning |
# |---|---|
# | 0 | The brief was printed |
# | 1 | A GitHub read failed |
# | 2 | The arguments are invalid, or the worktree is not in the state the role needs |
# | 4 | verifier: the branch has no open PR, or its head is not the worktree HEAD |
set -uo pipefail

# A repository selected by the caller's environment must never reach these commands.
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_PREFIX

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"

usage() {
  echo "$1" >&2
  echo "Usage: oe brief owner <owner/repo> <issue-number> <worktree> [<reason>]" >&2
  echo "       oe brief verifier <owner/repo> <issue-number> <worktree>" >&2
  exit 2
}

fail() {
  echo "oe brief: $1" >&2
  exit 1
}

refuse() {
  echo "oe brief: $1, so nothing was written" >&2
  exit 4
}

role="${1:-}"
case "${role}" in
owner) [[ $# -eq 4 || $# -eq 5 ]] || usage "Expected owner <owner/repo> <issue-number> <worktree> [<reason>]" ;;
verifier) [[ $# -eq 4 ]] || usage "Expected verifier <owner/repo> <issue-number> <worktree>" ;;
*) usage "Unknown role: ${role}" ;;
esac
[[ "$2" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "Invalid repository: $2"
[[ "$3" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Issue number: $3"
repo="$2"
n="$3"
wt="$4"
reason="${5:-}"
branch="${branch_prefix}${n}"

top="$(git -C "${wt}" rev-parse --show-toplevel 2>/dev/null)" || usage "Not a Git worktree: ${wt}"
[[ "$(cd "${top}" && pwd -P)" == "$(cd "${wt}" && pwd -P)" ]] || usage "Not the top of a worktree: ${wt}"
current="$(git -C "${wt}" symbolic-ref -q --short HEAD)"

err="$(mktemp)" || fail "mktemp failed"
trap 'rm -f "${err}"' EXIT

base="$(gh api "repos/${repo}" --jq '.default_branch' 2>"${err}")" ||
  fail "repository read for ${repo} failed: $(head -n1 "${err}")"
[[ -n "${base}" ]] || fail "repository read for ${repo} named no default branch"

if [[ "${role}" == owner ]]; then
  [[ "${current}" == "${branch}" ]] || usage "${wt} is on ${current:-a detached HEAD}, not ${branch}"
  if [[ -n "${reason}" ]]; then
    printf 'repo %s issue %s base %s worktree %s reason %s\n' "${repo}" "${n}" "${base}" "${wt}" "${reason}"
  else
    printf 'repo %s issue %s base %s worktree %s\n' "${repo}" "${n}" "${base}" "${wt}"
  fi
  exit 0
fi

[[ -z "${current}" ]] || usage "${wt} is on ${current}; a Verifier needs a detached HEAD"
sha="$(git -C "${wt}" rev-parse HEAD)" || usage "Cannot read the HEAD of ${wt}"

found="$(open_pr_head "${repo}" "${branch}" 2>"${err}")" || fail "$(head -n1 "${err}")"
pr="${found%%$'\t'*}"
head="${found#*$'\t'}"

[[ -n "${pr}" ]] || refuse "${branch} has no open pull request on ${repo}"
[[ "${head}" == "${sha}" ]] || refuse "PR #${pr} head is ${head}, not the worktree HEAD ${sha}"

printf 'repo %s issue %s sha %s base %s worktree %s\n' "${repo}" "${n}" "${sha}" "${base}" "${wt}"
