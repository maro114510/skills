#!/usr/bin/env bash
# oe end
#
# Records that an agent ended, then removes its worktree through oe worktree.
# oe ready reads the end time, so an agent that ended with no result holds its Issue 2 minutes later instead of after 6 hours.
#
# Usage
#
#   oe end <owner/repo> <issue-number> <start-time>
#
# - <start-time> is the `at=` time of the marker the agent's start wrote, in the form 2027-01-15T08:00:00Z.
# - oe start prints this command, filled in, as its last line.
# - Run it from the shared checkout, as oe worktree requires.
# - It records only the fact and the time of the end, never what the agent reported.
#
# What it writes
#
# - The marker is the last working marker line in the Issue body, which oe ready reads, and its form is oe-ready.jq's marker_pattern.
# - The end time is the current time in the form of the start time, added as the marker's last field: ` ended=<UTC end time>`.
# - Every other line of the body, and every line ending, stays as it was.
# - A marker that already has an end time keeps it, so a repeated run neither moves the end nor fails, and still removes the worktree.
# - A marker with another start time, or no marker, is left as it is and no worktree is removed. An agent that outlived its marker
#   must never end a later agent's marker or remove its worktree.
# - When the write fails, the marker keeps no end time and the worktree stays, so a later run can end it.
#
# Exit codes
#
# | Code | Meaning | Changed |
# |---|---|---|
# | 0 | The marker has the agent's end time, and the worktree and local branch are removed | The marker, a local worktree and branch |
# | 1 | A GitHub read or write, or removing the worktree, failed | Nothing, unless the worktree removal failed after the write |
# | 2 | The arguments are invalid | Nothing |
# | 4 | The Issue's marker has another start time, or there is none | Nothing |
set -uo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-bot.sh"

usage() {
  echo "$1" >&2
  echo "Usage: oe end <owner/repo> <issue-number> <start-time>" >&2
  exit 2
}

fail() {
  echo "oe end: $1" >&2
  exit 1
}

[[ $# -eq 3 ]] || usage "Expected <owner/repo>, <issue-number>, and <start-time>"
repo="$1"
n="$2"
at="$3"
[[ "${repo}" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "Invalid repository: ${repo}"
[[ "${n}" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Issue number: ${n}"
[[ "${at}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || usage "Invalid start time: ${at}"
now="${OE_NOW:-$(date -u +%s)}"
[[ "${now}" =~ ^[0-9]+$ ]] || usage "OE_NOW must be epoch seconds"

# The marker write carries the Bot, as the marker write of oe start does.
bot_env_start "${repo}" || fail "cannot act as the Bot on ${repo}"

err="$(mktemp)" || fail "mktemp failed"
trap 'rm -f "${err}"' EXIT

# The sentinel x keeps the body's trailing newlines, which command substitution would drop, and the newline gh adds goes with it.
body="$(gh_read api "repos/${repo}/issues/${n}" --jq '.body // ""' 2>"${err}" && printf x)" ||
  fail "reading the body of Issue #${n} failed: $(head -n1 "${err}")"
body="${body%x}"
body="${body%$'\n'}"

# Prints {state, body}: state is none without a marker, other for a marker of another start, ended for a marker of this
# start that already has an end time, and write for one that gets it, with body the Issue's body to write.
# The marker is read as oe ready reads it, after dropping carriage returns and trailing blanks, so a line oe ready reads as no marker is none here.
result="$(jq -cn --arg body "${body}" --arg at "${at}" --argjson now "${now}" '
  def pattern:
    "^<!-- oe:working role=(?<role>owner|verifier) at=(?<at>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z)( sha=(?<sha>[0-9a-f]{40}))?( session=(?<session>[^ ]+))?( ended=(?<ended>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z))? -->$";
  def plain: gsub("\r"; "") | sub("[ \t]+$"; "");
  ($body | split("\n")) as $lines
  | ([range(0; $lines | length) | select($lines[.] | plain | test(pattern))] | last) as $i
  | (if $i == null then null else ($lines[$i] | plain | capture(pattern)) end) as $m
  | if $m == null or ($m.role == "verifier" and $m.sha == null) then {state: "none", body: $body}
    elif $m.at != $at then {state: "other", body: $body}
    elif $m.ended != null then {state: "ended", body: $body}
    else
      {state: "write",
       body: ($lines | .[$i] |= (. as $line | (plain | sub(" -->$"; " ended=\($now | todate) -->")) + (if $line | endswith("\r") then "\r" else "" end)) | join("\n"))}
    end')" || fail "composing the end of Issue #${n} failed"

state="$(jq -r '.state' <<<"${result}")"
case "${state}" in
none | other)
  echo "oe end: the working marker of Issue #${n} is not the one started at ${at}, so nothing is written and no worktree is removed" >&2
  exit 4
  ;;
write)
  updated="$(jq -j '.body' <<<"${result}" && printf x)"
  updated="${updated%x}"
  gh api -X PATCH "repos/${repo}/issues/${n}" -f body="${updated}" >/dev/null 2>"${err}" ||
    fail "writing the end time on Issue #${n} failed: $(head -n1 "${err}")"
  ;;
esac

bash "${dir}/oe" worktree remove "${n}" || fail "recorded the end of Issue #${n}, but cannot remove its worktree"
