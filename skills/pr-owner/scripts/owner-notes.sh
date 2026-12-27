#!/usr/bin/env bash
# owner-notes.sh
#
# Writes the owner notes block in the body of an Owner's own pull request: what the person who merges has to know and no check shows.
# docs/design/orchestrate-epic.md § Decisions, Owner notes, says what belongs in it.
#
# Usage
#
#   owner-notes.sh <owner/repo> <issue-number> < notes
#
# - The notes are read from stdin, one item per line. They are the whole block: an earlier item left out is gone.
# - Empty notes remove the block.
# - The pull request is the open one from the Issue's branch in this repository, so no other body can be named.
# - A Bot worktree writes with a fresh Bot token.
#
# The block sits between the owner-notes and owner-notes-end markers, where an earlier block was, or at the body's end.
# Every other line stays as it is. A start marker whose end marker is gone is text, because dropping what follows it could lose a person's words.
# An item is one line of the list, with a word joiner inside each Issue reference, mention, task box, and HTML tag, so quoting one has no effect.
#
# oe verdict and review bots edit the same body, so the body is read again right before the write, and a change in between starts over from the new body.
# GitHub has no conditional write for a body, so a change that lands between that read and the write is still lost.
#
# Output
#
# - One line holding written or unchanged and the pull request's number, separated by a tab.
#
# Exit codes
#
# | Code | Meaning | Changed |
# |---|---|---|
# | 0 | The body holds the notes | The pull request's body, when it differed |
# | 1 | Bot authentication or a GitHub read or write failed | Nothing |
# | 2 | The arguments are invalid | Nothing |
# | 4 | The Issue's branch has no open pull request | Nothing |
set -uo pipefail

oe_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../orchestrate-epic/scripts" && pwd)" || exit 1
# shellcheck source-path=SCRIPTDIR/../../orchestrate-epic/scripts
source "${oe_dir}/oe-config.sh"
# shellcheck source-path=SCRIPTDIR/../../orchestrate-epic/scripts
source "${oe_dir}/oe-bot.sh"

usage() {
  echo "$1" >&2
  echo "Usage: owner-notes.sh <owner/repo> <issue-number> < notes" >&2
  exit 2
}

fail() {
  echo "owner-notes: $1" >&2
  exit 1
}

[[ $# -eq 2 ]] || usage "Expected <owner/repo> <issue-number>"
[[ "$1" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "Invalid repository: $1"
[[ "$2" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Issue number: $2"
repo="$1"
branch="${branch_prefix}$2"
# Times the body may change under this command before it gives up.
max_tries=5
notes="$(cat)" || usage "Cannot read the notes from stdin"
bot_env "${repo}" || fail "cannot act as the Bot on ${repo}"

err="$(mktemp)" || fail "mktemp failed"
trap 'rm -f "${err}"' EXIT

found="$(open_pr_head "${repo}" "${branch}" 2>"${err}")" || fail "$(head -n1 "${err}")"
pr="${found%%$'\t'*}"
if [[ -z "${pr}" ]]; then
  echo "owner-notes: ${branch} has no open pull request on ${repo}, so nothing was written" >&2
  exit 4
fi

# Prints the body and a final dot, which keeps a command substitution from dropping the body's own trailing newlines.
read_body() {
  gh api "repos/${repo}/pulls/${pr}" --jq '(.body // "") + "."' 2>"${err}"
}

# Prints the body $1, which ends in read_body's dot, with the notes in its block, and the dot again.
with_notes() {
  jq -jrn --arg body "${1%.}" --arg notes "${notes}" \
    --arg start "$(record_marker owner-notes)" --arg end "$(record_marker owner-notes-end)" '
    def bare: sub("\r$"; "");
    ($body | if test("\r\n") then "\r" else "" end) as $cr
    | [$notes | split("\n")[] | bare | sub("^\\s*([-*]\\s+)?"; "") | select(test("\\S"))
        # Defangs what would take effect: a reference after a closing keyword, a mention, a task item, and HTML, a marker included.
        | gsub("(?<p>#|gh-|/issues/)(?<d>[0-9])"; "\(.p)\u2060\(.d)"; "i") | gsub("@(?<w>[A-Za-z0-9])"; "@\u2060\(.w)")
        | sub("^\\[(?<box>[ xX])\\]"; "[\u2060\(.box)]") | gsub("<(?<t>[A-Za-z/!?])"; "<\u2060\(.t)")
        | "- \(.)"] as $items
    | (if $items == [] then [] else
        [$start, "**Owner notes: what no check shows**", ""] + $items + [$end] | map(. + $cr) end) as $block
    # The body without its blocks, and the line the first of them started at. An end marker closes the nearest start marker above it.
    | (reduce ($body | split("\n"))[] as $line ({out: [], open: null, at: null};
        if ($line | bare) == $start then .out += (.open // []) | .open = [$line]
        elif .open == null then .out += [$line]
        elif ($line | bare) == $end then .open = null | .at //= (.out | length)
        else .open += [$line] end) | .out += (.open // [])) as {$out, $at}
    | if $at == null and $block == [] then $body
      else
        (if $at == null and $out == [] then $block
          elif $at == null then ($out | .[-1] += $cr) + [$cr] + $block
          elif $block == [] and $at > 0 and ($out[$at - 1] | bare) == "" then $out[:$at - 1] + $out[$at:]
          else $out[:$at] + $block + $out[$at:] end)
        # The last line ends the body, so it carries no line end of its own.
        | if . == [] then "" else .[-1] |= bare | join("\n") end
      end
    | . + "."'
}

body="$(read_body)" || fail "reading the body of PR #${pr} failed, so nothing was written: $(head -n1 "${err}")"
for ((try = 1; try <= max_tries; try++)); do
  updated="$(with_notes "${body}")" || fail "building the notes for PR #${pr} failed, so nothing was written"
  if [[ "${updated}" == "${body}" ]]; then
    printf 'unchanged\t%s\n' "${pr}"
    exit 0
  fi
  latest="$(read_body)" || fail "reading the body of PR #${pr} again failed, so nothing was written: $(head -n1 "${err}")"
  if [[ "${latest}" == "${body}" ]]; then
    gh api -X PATCH "repos/${repo}/pulls/${pr}" -f body="${updated%.}" --jq '.number' >/dev/null 2>"${err}" ||
      fail "writing the notes in the body of PR #${pr} failed: $(head -n1 "${err}")"
    printf 'written\t%s\n' "${pr}"
    exit 0
  fi
  body="${latest}"
done
fail "the body of PR #${pr} changed after each of ${max_tries} reads, so nothing was written"
