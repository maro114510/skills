#!/usr/bin/env bash
# oe end
#
# Records that an agent ended, then removes its worktree through oe worktree.
# oe ready gives GitHub 2 minutes from the end to show a result before it holds the Issue.
#
# Usage
#
#   oe end <owner/repo> <issue-number> <start-time> <start-id>
#
# - The watcher oe start leaves runs it with the starting marker's time and unique ID once its agent has stopped.
# - Run it from the shared checkout. Cleanup requires a worktree marked with the same start ID.
# - The end is a comment keyed by the start ID. GitHub supplies its timestamp. A concurrent
#   Issue edit or marker replacement is safe because this command only appends a comment.
# - The first trusted end record determines the end time. A retry can finish cleanup without
#   moving that time. If the GitHub write fails, the worktree stays for a retry.
#
# Exit codes
#
# | Code | Meaning |
# |---|---|
# | 0 | The end is recorded and any matching worktree was removed with its local branch |
# | 1 | A GitHub read or write, or removing the worktree, failed |
# | 2 | The arguments are invalid |
# | 4 | The working marker is missing or belongs to another start, or local cleanup no longer belongs to this start |
set -uo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-bot.sh"

usage() {
  echo "$1" >&2
  echo "Usage: oe end <owner/repo> <issue-number> <start-time> <start-id>" >&2
  exit 2
}

fail() {
  echo "oe end: $1" >&2
  exit 1
}

[[ $# -eq 4 ]] || usage "Expected <owner/repo>, <issue-number>, <start-time>, and <start-id>"
repo="$1"
n="$2"
at="$3"
start_id="$4"
[[ "${repo}" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "Invalid repository: ${repo}"
[[ "${n}" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Issue number: ${n}"
[[ "${at}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || usage "Invalid start time: ${at}"
[[ "${start_id}" =~ ^[0-9a-f]{32}$ ]] || usage "Invalid start ID: ${start_id}"

bot_env_start "${repo}" || fail "cannot act as the Bot on ${repo}"
bot="$(bot_def)" || exit 1
rules="${bot}"$'\n'"def now_s: now; def marker_ttl: ${marker_ttl}; def marker_grace: ${marker_grace};"
rules+="$(printf '\n%s\n%s\n' "$(<"${dir}/oe-records.jq")" "$(<"${dir}/oe-marker.jq")")"
err="$(mktemp)" || fail "mktemp failed"
trap 'rm -f "${err}"' EXIT

body="$(gh_read api "repos/${repo}/issues/${n}" --jq '.body // ""' 2>"${err}")" ||
  fail "reading the body of Issue #${n} failed: $(head -n1 "${err}")"
marker="$(jq -nc --arg body "${body}" "${rules}"$'\n''$body | working_marker' 2>"${err}")" ||
  fail "reading the working marker of Issue #${n} failed: $(head -n1 "${err}")"
if ! jq -e --arg at "${at}" --arg id "${start_id}" '.at == $at and .id == $id' <<<"${marker}" >/dev/null; then
  echo "oe end: Issue #${n} has no working marker for start ${start_id} at ${at}" >&2
  exit 4
fi

comments="$(read_issue_comments "${repo}" "${n}" 2>"${err}")" ||
  fail "reading the comments of Issue #${n} failed: $(head -n1 "${err}")"
end_at="$(jq -r --argjson marker "${marker}" "${rules}"$'\n''end_time($marker.id) // empty' <<<"${comments}" 2>"${err}")" ||
  fail "reading the end time of Issue #${n} failed: $(head -n1 "${err}")"
if [[ -z "${end_at}" ]]; then
  record="$(printf '%s\n<!-- start=%s -->' "$(record_marker end)" "${start_id}")"
  gh api -X POST "repos/${repo}/issues/${n}/comments" -f body="${record}" >/dev/null 2>"${err}" ||
    fail "recording the end of Issue #${n} failed: $(head -n1 "${err}")"
fi

bash "${dir}/oe" worktree remove "${n}" --start-id "${start_id}"
case $? in
0) exit 0 ;;
4) exit 4 ;;
*) fail "recorded the end of Issue #${n}, but cannot remove its worktree" ;;
esac
