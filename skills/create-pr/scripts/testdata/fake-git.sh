#!/bin/bash
# A stand-in for git in the tests of create-linked-pr.sh, whose state files are in STUB_DIR.
# The current branch comes from current, feat-x when absent, and gh-merge-base per branch from merge-base.<branch>.
# Local HEAD is local_sha. The remote tip of <branch> is remote.<branch>, else local_sha, as if pushed;
# no_remote.<branch> means origin has no such branch. origin's URL is origin_url, else the o/r repository.
# Each call is logged to git_log.
d="${STUB_DIR}"
local_sha=1111111111111111111111111111111111111111
printf '%s\n' "$*" >>"${d}/git_log"
case "$*" in
"branch --show-current") if [[ -f "${d}/current" ]]; then cat "${d}/current"; else echo feat-x; fi ;;
"config --get branch."*".gh-merge-base")
  b="${3#branch.}"
  [[ -f "${d}/merge-base.${b%.gh-merge-base}" ]] || exit 1
  cat "${d}/merge-base.${b%.gh-merge-base}"
  ;;
"rev-parse HEAD") echo "${local_sha}" ;;
"remote get-url origin") if [[ -f "${d}/origin_url" ]]; then cat "${d}/origin_url"; else echo "https://github.com/o/r.git"; fi ;;
"ls-remote origin refs/heads/"*)
  b="${3#refs/heads/}"
  [[ -f "${d}/no_remote.${b}" ]] && exit 0
  [[ ! -f "${d}/remote.${b}" ]] || local_sha="$(<"${d}/remote.${b}")"
  printf '%s\trefs/heads/%s\n' "${local_sha}" "${b}"
  ;;
*) exit 1 ;;
esac
