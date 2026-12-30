#!/usr/bin/env bash
# A stand-in for git in the tests of create-linked-pr.sh, whose state files are in STUB_DIR.
# The current branch comes from current, feat-x when absent, and gh-merge-base per branch from merge-base.<branch>.
# Local HEAD is local_sha. The remote tip of <branch> is remote.<branch>, else local_sha, as if pushed;
# no_remote.<branch> means origin has no such branch. origin's URL is origin_url, else the o/r repository.
# Each call is logged to git_log.
d="${STUB_DIR}"
local_sha=1111111111111111111111111111111111111111
printf '%s\n' "$*" >>"${d}/git_log"
case "$*" in
"branch --show-current") cat "${d}/current" 2>/dev/null || echo feat-x ;;
"config --get branch."*".gh-merge-base")
  b="${3#branch.}"
  cat "${d}/merge-base.${b%.gh-merge-base}" 2>/dev/null || exit 1
  ;;
"rev-parse HEAD") echo "${local_sha}" ;;
"remote get-url origin") cat "${d}/origin_url" 2>/dev/null || echo "https://github.com/o/r.git" ;;
"ls-remote origin refs/heads/"*)
  b="${3#refs/heads/}"
  [[ -f "${d}/no_remote.${b}" ]] && exit 0
  printf '%s\trefs/heads/%s\n' "$(cat "${d}/remote.${b}" 2>/dev/null || echo "${local_sha}")" "${b}"
  ;;
*) exit 1 ;;
esac
