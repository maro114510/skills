#!/usr/bin/env bash
# Prints the one step feature-verify takes next for a Verification Issue, as one JSON object.
# It writes nothing to GitHub and changes no checkout: it only reads GitHub and fetches the default branch.
# Usage: next-step.sh <issue number or URL> [<first run's results> [<second run's results>]]
#   Results are one word per behavior, in the order the verify step listed them, joined by commas:
#   holds, missing, or unobserved.
# Every call reads the Issue again, so one closed or blocked during a run stops before anything is written.
#
# | step | When | Fields besides step and issue |
# |---|---|---|
# | stop | The Issue is closed, a child of an Epic, holds no behavior or more than the heading and one list, or an Issue that blocks it is not done | reason |
# | guide | The default branch has no VERIFICATION.md | commit, existing: the open Issue that already writes it, or null |
# | verify | Nothing has run yet | commit, behaviors |
# | verify-again | The first run did not see every behavior hold | none |
# | close | Each behavior held in at least one run | behaviors |
# | repair | A behavior held in neither run, and fewer than two repairs merged | behaviors, failed, repairs |
# | ask | A behavior held in neither run, and two repairs merged | behaviors, failed, repairs, mention |
#
# - A behavior is {n, text, results}, and failed holds those that held in neither run.
# - repairs holds the URL of every closed repair. Only one closed as completed counts as merged.
# - A repair and the Issue that writes the guide are known by a marker line in the body. The marker is trusted because
#   only someone with triage access can make an Issue block another; an unlinked guide Issue needs a trusted author.
# - mention is the repository's owner, or in an organization the Issue's author, who approved its behavior.
# Exit: 0 printed, 1 GitHub or origin could not be read or the Issue has more blockers than one read returns,
#   2 usage error, an origin not on GitHub, or results that do not match the behaviors.
set -uo pipefail

usage() {
  echo "feature-verify: $1" >&2
  echo "Usage: next-step.sh <issue number or URL> [<first results> [<second results>]]" >&2
  exit 2
}

fail() {
  echo "feature-verify: $1" >&2
  exit 1
}

[[ $# -ge 1 && $# -le 3 ]] || usage "Expected an Issue and at most two results"
command -v jq >/dev/null 2>&1 || usage "jq is required"
command -v gh >/dev/null 2>&1 || usage "gh is required"

origin="$(git remote get-url origin 2>/dev/null)" || usage "Not inside a Git repository with an origin remote"
origin_re='github\.com[:/]([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)/?$'
[[ "${origin}" =~ ${origin_re} ]] || usage "origin is not a GitHub repository: ${origin}"
owner="${BASH_REMATCH[1]}"
repo="${BASH_REMATCH[2]%.git}"

number="$1"
issue_re='^https://github\.com/([^/]+/[^/]+)/issues/([0-9]+)$'
if [[ "${number}" =~ ${issue_re} ]]; then
  number="${BASH_REMATCH[2]}"
  [[ "$(tr '[:upper:]' '[:lower:]' <<<"${BASH_REMATCH[1]}")" == "$(tr '[:upper:]' '[:lower:]' <<<"${owner}/${repo}")" ]] ||
    usage "$1 is not an Issue of ${owner}/${repo}"
fi
[[ "${number}" =~ ^[1-9][0-9]*$ ]] || usage "Not an Issue number or URL: $1"
shift
for results in "$@"; do
  [[ "${results}" =~ ^(holds|missing|unobserved)(,(holds|missing|unobserved))*$ ]] ||
    usage "Not results of holds, missing, or unobserved: ${results}"
done

# shellcheck disable=SC2016 # the variables are GraphQL's.
query='query($owner: String!, $repo: String!, $number: Int!) {
  repository(owner: $owner, name: $repo) {
    owner { __typename login }
    defaultBranchRef { name }
    issue(number: $number) {
      url state body bodyHTML
      author { login }
      parent { url }
      blockedBy(first: 100) { totalCount nodes { url state stateReason body } }
    }
  }
}'
read_issue="$(gh api graphql -f query="${query}" -F owner="${owner}" -F repo="${repo}" -F number="${number}")" ||
  fail "cannot read Issue ${number} of ${owner}/${repo}"

# Everything but the guide is decided here. A verify step still needs the commit and the guide, which only git holds.
# shellcheck disable=SC2016 # the variables are jq's.
decide='
def marked($kind): (.body // "") | split("\n") | any(sub("\\s+$"; "") == "<!-- feature-verify:\($kind) -->");

# The top-level items of the list under the heading, each with its nested lines, and in stray whether the body holds a
# line that is neither blank, that heading, part of an item, nor one unindented comment, which can be a behavior or a
# condition of one. under is whether the heading has been read.
# fence is the opening run of the code block the line is in, with its indentation. As on GitHub, a bare run of the same character and at
# least that length closes it, backticks followed by another backtick open none, and an unindented line ends the block of an item, which is
# one indented at least to column, where the text of the latest item starts.
def behaviors:
  reduce ((. // "") | split("\n")[] | sub("\\s+$"; "")) as $line ({under: false, fence: "", column: 0, stray: false, items: []};
    .column as $column
    | if $column > 0 and (.fence | test("^\\s{\($column)}")) and ($line | test("^\\S")) then .fence = "" else . end
    | (.fence != "") as $code
    | ($line | [match("^\\s*(```+(?=[^`]*$)|~~~+)").string][0] // "") as $run
    | if ($code | not) and ($line | test("^#{1,6}[ \t]")) then
        if $line | test("^#+[ \t]+(expected behavior|期待する動作)[\\s#]*$"; "i") then .under = true
        else .stray = true end
      elif .under and ($code | not) and ($line | test("^([-*+]|[0-9]{1,9}[.)])[ \t]+[^ \t]")) then
        .column = ($line | match("^([-*+]|[0-9]{1,9}[.)])[ \t]+").length)
        | .items += [$line[.column:]]
      elif $line == "" and (.items | length) == 0 or (($code | not) and ($line | test("^<!--((?!-->).)*-->$"))) then .
      elif (.items | length) == 0 or ((($code or $run != "") | not) and ($line | test("^\\S"))) then .stray = true
      else .items[-1] += "\n" + $line
      end
    | (.fence | sub("^\\s+"; "")) as $open
    | if $code | not then .fence = $run
      elif $line | sub("^\\s+"; "") | startswith($open) and test("^(`+|~+)$") then .fence = "" else . end)
  | .items |= map(sub("\\s+$"; ""));

# What GitHub shows: top holds the name of each top-level element, or "text" for text outside every element, and items
# counts the items of the top-level lists. open holds the elements the token is inside.
def shown:
  reduce scan("<!--[\\s\\S]*?-->|</?[a-zA-Z](?:\"[^\"]*\"|[^\">])*>|[^<]+|<") as $token ({open: [], top: [], items: 0};
    if $token | startswith("<!--") then .
    elif $token | test("^</[a-zA-Z]") then .open |= .[:-1]
    elif $token | test("^<[a-zA-Z]") then
      ($token | capture("^<(?<name>[a-zA-Z0-9-]+)").name | ascii_downcase) as $name
      | if .open == [] then .top += [$name] else . end
      | if $name == "li" and (.open | length) == 1 then .items += 1 else . end
      | if ($name | IN("br", "hr", "img", "input", "source", "track", "wbr")) or ($token | endswith("/>")) then .
        else .open += [$name] end
    elif .open == [] and ($token | test("[^ \t\r\n]")) then .top += ["text"]
    else . end);

def heading_and_list($count):
  (.top | length == 2 and (.[0] | test("^h[1-6]$")) and (.[1] | IN("ul", "ol"))) and .items == $count;

.data.repository as $r | $r.issue as $issue
| if $issue == null then error("no such Issue") else . end
| if $issue.blockedBy | .totalCount > (.nodes | length) then error("more blockers than one read returns") else . end
| $issue.blockedBy.nodes as $blockers
| ($blockers | map(select(marked("repair")))) as $repairs
| ($blockers | map(select((marked("repair") or marked("guide")) | not))) as $implementation
| ($blockers | map(select(.state == "OPEN") | "\(.url) is still open")
    + ($implementation | map(select(.state != "OPEN" and .stateReason != "COMPLETED")
      | "\(.url) is closed as \(.stateReason // "unknown" | ascii_downcase | gsub("_"; " "))"))) as $undone
| ($issue.body | behaviors) as {items: $texts, stray: $stray}
| ($runs | map(split(","))) as $runs
| def stop($reason): {step: "stop", issue: $issue.url, reason: $reason};
  if $issue.state != "OPEN" then stop("the Verification Issue is closed, which withdraws the consent to verify it")
  elif $issue.parent != null then stop("it is a child of \($issue.parent.url), and this skill does not cover the Feature of an Epic")
  elif ($texts | length) == 0 then stop("its body has no list under the heading Expected behavior")
  elif $stray or ($issue.bodyHTML | shown | heading_and_list($texts | length) | not) then
    stop("its body must hold only the Expected behavior heading and one list; write each condition into the item it belongs to")
  elif ($implementation | length) == 0 then stop("no implementation Issue blocks it, so nothing shows that its Feature has merged")
  elif ($undone | length) > 0 then stop($undone | join("; "))
  elif any($runs[]; length != ($texts | length)) then {step: "mismatch", count: ($texts | length)}
  else
    [range($texts | length) as $i | {n: ($i + 1), text: $texts[$i], results: ($runs | map(.[$i]))}] as $behaviors
    | ($behaviors | map(select(.results | index("holds") | not))) as $failed
    | ($repairs | map(select(.stateReason == "COMPLETED")) | length) as $merged
    | {issue: $issue.url} + (
        if ($runs | length) == 0 then {step: "verify", branch: $r.defaultBranchRef.name, behaviors: $behaviors}
        elif ($failed | length) == 0 then {step: "close", behaviors: $behaviors}
        elif ($runs | length) == 1 then {step: "verify-again"}
        else {step: "repair", behaviors: $behaviors, failed: $failed, repairs: ($repairs | map(.url))}
          | if $merged >= 2 then
              .step = "ask"
              | .mention = (if $r.owner.__typename == "User" then $r.owner.login else $issue.author.login end)
            else . end
        end)
  end'
next="$(jq -c "${decide}" --argjson runs "$(jq -nc '$ARGS.positional' --args -- "$@")" <<<"${read_issue}")" ||
  fail "cannot decide from what GitHub returned for Issue ${number}"
step="$(jq -r .step <<<"${next}")"
[[ "${step}" != mismatch ]] || usage "The Issue lists $(jq -r .count <<<"${next}") behaviors, and each run needs one result for each"
if [[ "${step}" != verify ]]; then
  printf '%s\n' "${next}"
  exit 0
fi

branch="$(jq -r .branch <<<"${next}")"
git fetch -q --no-tags origin "+refs/heads/${branch}:refs/remotes/origin/${branch}" >&2 || fail "cannot fetch ${branch}"
commit="$(git rev-parse --verify "refs/remotes/origin/${branch}^{commit}")" || fail "cannot resolve ${branch}"
guide="$(git ls-tree --name-only "${commit}" -- ':(top)VERIFICATION.md')" || fail "cannot read ${commit}"
if [[ -n "${guide}" ]]; then
  jq -c --arg commit "${commit}" 'del(.branch) + {commit: $commit}' <<<"${next}"
  exit 0
fi

# One guide serves every Verification Issue of the repository, so an Issue that already writes it is reused.
open="$(gh api --paginate "repos/${owner}/${repo}/issues?state=open&per_page=100")" ||
  fail "cannot read the open Issues of ${owner}/${repo}"
jq -sc --arg commit "${commit}" --argjson next "${next}" '
  add // [] | map(select(.pull_request == null and (.author_association | IN("OWNER", "MEMBER", "COLLABORATOR"))
    and ((.body // "") | split("\n") | any(sub("\\s+$"; "") == "<!-- feature-verify:guide -->"))))
  | {step: "guide", issue: $next.issue, commit: $commit, existing: (.[0].html_url // null)}' <<<"${open}" ||
  fail "cannot read the open Issues of ${owner}/${repo}"
