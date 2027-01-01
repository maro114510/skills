#!/usr/bin/env bash
# Makes the one change a step of feature-verify asks for, on GitHub or as a verifier's worktree, and prints its URL or path.
# Run it in the clone that holds the Issue. <issue> is the Verification Issue's number or URL, and <body> a file.
#
# | Usage: act.sh | Does |
# |---|---|
# | worktree <commit> | Makes a detached worktree outside the clone |
# | remove-worktree <path> | Removes it, with everything the verifier left in it |
# | close <issue> <body> | Comments the evidence, then closes the Issue as completed. A comment that fails leaves it open |
# | ask <issue> <body> | Comments the question |
# | repair <issue> <body> | Files the repair, which blocks the Issue |
# | guide <issue> <body> | Files the Issue that writes VERIFICATION.md, which blocks the Issue |
# | link <issue> <existing> | Makes an Issue that already writes the guide block the Issue |
#
# - next-step.sh knows a filed Issue by the marker line this script adds to its body, and counts only one that blocks the Issue.
# - gh can fail after GitHub made the Issue, and then prints no URL. So filing looks among the account's open Issues before it
#   creates one and after a create that failed. One that an earlier run left unlinked gets this run's body, so it names what failed now.
# - gh gets <issue> as given, because it can read a bare number as an Issue of another remote's repository.
# - A title holds no text of a behavior, because a shell would run what a behavior quotes in backticks.
# Exit: 0 done, 1 a change or a read failed and the message says what is left, 2 usage error.
set -uo pipefail

usage() {
  echo "feature-verify: $1" >&2
  echo "Usage: act.sh worktree <commit> | remove-worktree <path> | close|ask|repair|guide <issue> <body file> | link <issue> <existing>" >&2
  exit 2
}

fail() {
  echo "feature-verify: $1" >&2
  exit 1
}

# link <url>: makes the Issue block the Verification Issue, and prints its URL.
link() {
  gh issue edit "${issue}" --add-blocked-by "$1" >/dev/null || fail "$1 does not block ${issue}. Run the same command again"
  echo "$1"
}

# filed <title> <marker>: prints the URL of the newest open Issue of this account with both, or nothing.
filed() {
  gh issue list --author @me --state open --limit 100 --json url,title,body |
    jq -r --arg title "$1" --arg marker "$2" 'map(select(.title == $title and (.body | contains($marker))))[0].url // empty'
}

# marked <marker>: prints the body with the marker as its last line.
marked() { cat -- "${body}" && printf '\n%s\n' "$1"; }

# file <kind> <title>: files the body as one Issue with the marker of its kind, and links it.
file() {
  local marker="<!-- feature-verify:$1 -->" title="$2" url
  url="$(filed "${title}" "${marker}")" || fail "cannot read the open Issues, so nothing was filed"
  if [[ -n "${url}" ]]; then
    marked "${marker}" | gh issue edit "${url}" --body-file - >/dev/null || fail "${url} was filed earlier and holds an older body. Run the same command again"
  else
    url="$(marked "${marker}" | gh issue create --title "${title}" --body-file -)" ||
      url="$(filed "${title}" "${marker}")" || fail "cannot tell whether the Issue was filed. Run the same command again"
    [[ -n "${url}" ]] || fail "the Issue was not filed"
  fi
  link "${url}"
}

[[ $# -ge 1 ]] || usage "Expected a command"
command="$1"
shift

case "${command}" in
worktree | remove-worktree) [[ $# -eq 1 ]] || usage "${command} takes one argument" ;;
close | ask | repair | guide | link)
  [[ $# -eq 2 ]] || usage "${command} takes two arguments"
  issue="$1"
  number="${issue##*/}"
  body="$2"
  [[ "${number}" =~ ^[1-9][0-9]*$ ]] || usage "Not an Issue number or URL: $1"
  [[ "${command}" == link || -f "${body}" ]] || usage "Missing file: ${body}"
  ;;
*) usage "Unknown command: ${command}" ;;
esac

case "${command}" in
worktree)
  worktree="$(mktemp -d)" || fail "cannot make a directory"
  git worktree add --detach "${worktree}" "$1" >&2 || fail "cannot make a worktree of $1"
  echo "${worktree}"
  ;;
remove-worktree) git worktree remove --force "$1" >&2 || fail "cannot remove $1" ;;
close)
  gh issue comment "${issue}" --body-file "${body}" || fail "the evidence was not written, so ${issue} stays open"
  gh issue close "${issue}" --reason completed >&2 || fail "the evidence was written, but ${issue} is not closed"
  ;;
ask) gh issue comment "${issue}" --body-file "${body}" || fail "the question was not written" ;;
repair) file repair "Restore the expected behavior listed in #${number}" ;;
guide) file guide "Write VERIFICATION.md" ;;
link) link "$2" ;;
esac
