#!/usr/bin/env bash
# Runs one pass of implement's separate-context review with self-review.sh, and prints whether it completed.
# Usage: review-pass.sh <harness> <worktree-path> <base-branch> [<request-file> [<reviewed-head>]]
# With a <request-file>, the pass is the scope review, which runs first. Without one, or with an empty one, it is the code review.
# The range is every commit from the merge base of origin/<base-branch> to HEAD. The scope review fetches the base, because
# a stale one puts commits already merged into it in the range. The code review does not, so both cover the same range.
# With <reviewed-head>, the range is only the commits after it, so a pass after a fix costs what the fix does. When it is no
# longer an ancestor of HEAD, as after a reset or rebase, it does not bound the fix, and the full range is reviewed.
# A review that failed, printed nothing, or ended unfinished runs once more, unless REVIEW_ONCE is set, as by a caller whose
# own rerun is the second attempt. One that changed the worktree never does.
# The output of every attempt is printed, then the last line says how the pass ended:
#   REVIEW completed head=<sha>   the reviewer finished, which does not mean that it found nothing
#   REVIEW not-run (<reason>)     no attempt completed
#   REVIEW stop (<reason>)        the fetch failed, or the reviewer changed the worktree or moved HEAD
# Exit: 0 completed, 1 not-run or stop.
set -uo pipefail

# judge <exit> <output>: what follows from one run of self-review.sh: completed, retry, not-run, or stop, with its reason.
# Exit 0 alone is not enough: only its result line shows that the review finished.
judge() {
  local last="${2##*$'\n'}" before="${2%$'\n'*}" head
  case "$1" in
  0)
    if [[ "${last}" == "SELF_REVIEW status=reviewed "* ]]; then
      head="${last#* head=}"
      echo "completed head=${head%% *}"
    else
      echo "not-run (no result line)"
    fi
    ;;
  1)
    before="${before##*$'\n'}"
    [[ "${before}" == REVIEWER_EXIT=* ]] || before=""
    echo "retry (failed${before:+, ${before}})"
    ;;
  2) echo "not-run (${last})" ;;
  3) echo "stop (the reviewer changed the worktree or moved HEAD)" ;;
  4) echo "retry (empty)" ;;
  5) echo "retry (incomplete)" ;;
  *) echo "not-run (exit $1)" ;;
  esac
}
# The tests source this file for the function above.
[[ "${BASH_SOURCE[0]}" == "$0" ]] || return 0

harness="${1:-}"
worktree="${2:-}"
base_branch="${3:-}"
request_file="${4:-}"
from="${5:-}"

finish() {
  echo "REVIEW $1"
  [[ "$1" == completed* ]]
  exit
}

if [[ -n "${request_file}" ]]; then
  git -C "${worktree}" fetch -q origin "${base_branch}" || finish "stop (fetching ${base_branch} from origin failed)"
fi
if [[ -z "${from}" ]] || ! git -C "${worktree}" merge-base --is-ancestor "${from}" HEAD; then
  from="origin/${base_branch}"
fi
command -v "${harness}" >/dev/null || finish "not-run (${harness} is not on PATH)"

for _ in 1 2; do
  output="$(bash "$(dirname "$0")/self-review.sh" "${harness}" "${worktree}" "${from}" "${request_file}" 2>&1)"
  outcome="$(judge "$?" "${output}")"
  printf '%s\n' "${output}"
  [[ "${outcome}" == retry* && -z "${REVIEW_ONCE:-}" ]] || break
done
if [[ "${outcome}" == stop* ]]; then
  git -C "${worktree}" status --short
  git -C "${worktree}" log --oneline -5
fi
finish "${outcome/#retry/not-run}"
