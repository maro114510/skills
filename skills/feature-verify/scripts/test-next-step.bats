#!/usr/bin/env bats
# Tests for next-step.sh against a local repository whose origin is a bare repository on disk. GitHub is faked: gh is a
# stub on PATH that prints the Verification Issue and the open Issues written by the helpers below.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# shellcheck disable=SC2016 # the backticks are literal Markdown in the Issue bodies.

bats_require_minimum_version 1.5.0

setup() {
  target="${BATS_TEST_DIRNAME}/next-step.sh"
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_PREFIX
  origin="${BATS_TEST_TMPDIR}/github.com/o/r.git"
  git init -q --bare -b main "${origin}"
  git -C "${origin}" config core.hooksPath /dev/null
  git clone -q "${origin}" "${BATS_TEST_TMPDIR}/pusher" 2>/dev/null
  git init -q -b main "${BATS_TEST_TMPDIR}/repo"
  cd "${BATS_TEST_TMPDIR}/repo" || return 1
  git remote add origin "${origin}"
  push_to_main VERIFICATION.md

  blockers='[]'
  open_issues='[]'
  state=OPEN
  parent=null
  repo_owner='{"__typename": "User", "login": "o"}'
  body=$'## Expected behavior\n\n- `greet Ann` prints `Hello, Ann`\n- `greet` alone exits 2'
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
  cat >"${BATS_TEST_TMPDIR}/bin/gh" <<STUB
#!/usr/bin/env bash
case "\$*" in
"api graphql "*"owner=o"*"repo=r"*"number=9"*) cat "${BATS_TEST_TMPDIR}/issue.json" ;;
"api --paginate repos/o/r/issues?state=open"*) cat "${BATS_TEST_TMPDIR}/open.json" ;;
*) echo "unexpected gh call: \$*" >&2; exit 1 ;;
esac
STUB
  chmod +x "${BATS_TEST_TMPDIR}/bin/gh"
}

# Commits file $1 to main on origin only, so the clone under test does not have the commit yet.
push_to_main() {
  local git=(git -C "${BATS_TEST_TMPDIR}/pusher" -c user.email=t@example.invalid -c user.name=t -c core.hooksPath=/dev/null)
  echo text >"${BATS_TEST_TMPDIR}/pusher/$1"
  "${git[@]}" add "$1"
  "${git[@]}" commit -q -m "add $1"
  "${git[@]}" push -q origin HEAD:main 2>/dev/null
}

# Removes VERIFICATION.md from main on origin.
remove_guide_from_main() {
  local git=(git -C "${BATS_TEST_TMPDIR}/pusher" -c user.email=t@example.invalid -c user.name=t -c core.hooksPath=/dev/null)
  "${git[@]}" rm -q VERIFICATION.md
  "${git[@]}" commit -q -m "remove the guide"
  "${git[@]}" push -q origin HEAD:main 2>/dev/null
}

# Adds Issue $1 that blocks the Verification Issue, in state $2: open, or its close reason, with body $3.
blocker() {
  local s=CLOSED reason="$2"
  [ "$2" != open ] || { s=OPEN && reason=""; }
  blockers="$(jq -c --argjson n "$1" --arg s "${s}" --arg r "${reason}" --arg b "${3:-Add greet}" \
    '. + [{number: $n, url: "https://github.com/o/r/issues/\($n)", state: $s, stateReason: (if $r == "" then null else $r end), body: $b}]' <<<"${blockers}")"
}

repair() { blocker "$1" "$2" $'## Observed instead\n\nnothing\n\n<!-- feature-verify:repair -->'; }

# Adds open Issue $1 whose author's association is $2 and whose body marks it as the one that writes the guide.
open_guide_issue() {
  open_issues="$(jq -c --argjson n "$1" --arg a "$2" \
    '. + [{number: $n, html_url: "https://github.com/o/r/issues/\($n)", author_association: $a, body: "Write it\n\n<!-- feature-verify:guide -->"}]' <<<"${open_issues}")"
}

# Runs next-step.sh on Verification Issue 9, with the results given.
next_step() {
  jq -n --argjson blockers "${blockers}" --arg state "${state}" --argjson parent "${parent}" --argjson owner "${repo_owner}" \
    --arg body "${body}" --argjson more "${more_blockers:-0}" '{data: {viewer: {login: "me"}, repository: {
      owner: $owner, defaultBranchRef: {name: "main"}, issue: {
        url: "https://github.com/o/r/issues/9", state: $state, body: $body, parent: $parent,
        author: {__typename: "User", login: "writer"},
        blockedBy: {totalCount: ($blockers | length + $more), nodes: $blockers}}}}}' >"${BATS_TEST_TMPDIR}/issue.json"
  printf '%s\n' "${open_issues}" >"${BATS_TEST_TMPDIR}/open.json"
  run --separate-stderr bash "${target}" "${issue_arg:-9}" "$@"
}

field() { jq -r "$1" <<<"${output}"; }

# --- before any run ---

@test "with every implementation Issue completed, the step is to verify each behavior at the head of main on origin" {
  blocker 3 COMPLETED
  blocker 4 COMPLETED
  next_step
  [ "${status}" -eq 0 ]
  [ "$(field .step)" = verify ]
  [ "$(field .commit)" = "$(git -C "${origin}" rev-parse main)" ]
  [ "$(field '.behaviors | length')" -eq 2 ]
  [ "$(field '.behaviors[0].text')" = '`greet Ann` prints `Hello, Ann`' ]
  [ "$(field '.behaviors[1].text')" = '`greet` alone exits 2' ]
}

@test "the Japanese heading holds the behaviors too" {
  body=$'## 背景\n\n- 別の話\n\n## 期待する動作\n\n- 挨拶が出る\n'
  blocker 3 COMPLETED
  next_step
  [ "$(field .step)" = verify ]
  [ "$(field '.behaviors | map(.text) | join("|")')" = 挨拶が出る ]
}

@test "a behavior keeps its nested lines and code block, and the section ends at the next heading" {
  body=$'## Expected behavior\r\n\r\n- `greet -f names` prints:\r\n  ```\r\n  # list\r\n  - Ann\r\n  ```\r\n- second\r\n  - detail\r\n\r\n<!-- created-by: create-github-issues -->\r\n\r\n## Notes\r\n\r\n- not a behavior'
  blocker 3 COMPLETED
  next_step
  [ "$(field '.behaviors | length')" -eq 2 ]
  [ "$(field '.behaviors[0].text')" = $'`greet -f names` prints:\n  ```\n  # list\n  - Ann\n  ```' ]
  [ "$(field '.behaviors[1].text')" = $'second\n  - detail' ]
}

# Sets the body to two behaviors and a Notes section, where the first behavior holds the indented lines $1.
first_behavior_holds() {
  body=$'## Expected behavior\n\n- first\n'"$1"$'\n- second\n\n## Notes\n\n- not a behavior'
}

# Fails unless the step is to verify two behaviors, the first with the lines $1 and the second alone.
expect_first_holds() {
  [ "$(field .step)" = verify ] || return 1
  [ "$(field '.behaviors | length')" -eq 2 ] || return 1
  [ "$(field '.behaviors[0].text')" = $'first\n'"$1" ] || return 1
  [ "$(field '.behaviors[1].text')" = second ] || return 1
}

@test "a fence of the other character inside a behavior's code block does not swallow the next behavior" {
  blocker 3 COMPLETED
  block=$'  ```\n  ~~~\n  ```'
  first_behavior_holds "${block}"
  next_step
  expect_first_holds "${block}"
}

@test "a shorter fence inside a behavior's longer code block does not swallow the next behavior" {
  blocker 3 COMPLETED
  block=$'  ````\n  ```\n  ````'
  first_behavior_holds "${block}"
  next_step
  expect_first_holds "${block}"
}

@test "a line of code that starts and ends with three backticks does not swallow the next behavior" {
  blocker 3 COMPLETED
  block=$'  ```\n  ```greet Ann```\n  ```'
  first_behavior_holds "${block}"
  next_step
  expect_first_holds "${block}"
  block=$'  ```greet Ann```'
  first_behavior_holds "${block}"
  next_step
  expect_first_holds "${block}"
}

@test "a behavior's code block that is never closed ends at the next behavior" {
  blocker 3 COMPLETED
  block=$'  ```\n  greet Ann'
  first_behavior_holds "${block}"
  next_step
  expect_first_holds "${block}"
}

@test "an unindented code block that holds another fence keeps its lines out of the list" {
  blocker 3 COMPLETED
  for block in $'```\n~~~\n- code\n```' $'````\n```\n- code\n````' $'```\n```greet Ann```\n- code\n```' $'```\n```sh\n- code\n```'; do
    first_behavior_holds "${block}"
    next_step
    expect_first_holds "${block}"
  done
}

@test "a code block indented less than the behavior's text stands outside it, so its unindented lines stay code" {
  blocker 3 COMPLETED
  block=$'  ```\n# comment\n- code\n  ```'
  body=$'## Expected behavior\n\n1. first\n'"${block}"$'\n2. second\n\n## Notes\n\n- not a behavior'
  next_step
  expect_first_holds "${block}"
}

@test "unindented text after a behavior's code block that holds another fence stops the run" {
  blocker 3 COMPLETED
  body=$'## Expected behavior\n\n- first\n  ```\n  ~~~\n  ```\n- second\n\nAll of the above apply only when logged out.'
  next_step
  [ "$(field .step)" = stop ]
  [[ "$(field .reason)" == *"outside its list"* ]] || return 1
}

@test "a subheading or text before the list, which could hold a condition no verifier would get, stops the run" {
  blocker 3 COMPLETED
  body=$'## Expected behavior\n\n- first\n\n### When offline\n\n- second'
  next_step
  [ "$(field .step)" = stop ]
  [[ "$(field .reason)" == *"outside its list"* ]] || return 1
  body=$'## Expected behavior\n\nRun `logout` first.\n\n- first'
  next_step
  [ "$(field .step)" = stop ]
}

@test "unindented text between or after the items, which could hold a condition of another item, stops the run" {
  blocker 3 COMPLETED
  body=$'## Expected behavior\n\n- first\n\n**When offline**\n\n- second'
  next_step
  [ "$(field .step)" = stop ]
  body=$'## Expected behavior\n\n- first\nWhen offline:\n- second'
  next_step
  [ "$(field .step)" = stop ]
  body=$'## Expected behavior\n\n- first\n- second\n\nAll of the above apply only when logged out.'
  next_step
  [ "$(field .step)" = stop ]
}

@test "an open implementation Issue stops the run and is named" {
  blocker 3 COMPLETED
  blocker 4 open
  next_step
  [ "$(field .step)" = stop ]
  [[ "$(field .reason)" == *"https://github.com/o/r/issues/4 is still open"* ]] || return 1
  [[ "$(field .reason)" != *"issues/3"* ]] || return 1
}

@test "an implementation Issue closed as not planned or as a duplicate stops the run and is named" {
  blocker 3 NOT_PLANNED
  blocker 4 DUPLICATE
  next_step
  [ "$(field .step)" = stop ]
  [[ "$(field .reason)" == *"issues/3 is closed as not planned"* ]] || return 1
  [[ "$(field .reason)" == *"issues/4 is closed as duplicate"* ]] || return 1
}

@test "an Issue no implementation Issue blocks stops the run" {
  repair 5 COMPLETED
  next_step
  [ "$(field .step)" = stop ]
  [[ "$(field .reason)" == *"no implementation Issue"* ]] || return 1
}

@test "a closed Verification Issue stops the run" {
  state=CLOSED
  blocker 3 COMPLETED
  next_step
  [ "$(field .step)" = stop ]
  [[ "$(field .reason)" == *"is closed"* ]] || return 1
}

@test "a child Issue of an Epic is refused, naming the Epic" {
  parent='{"url": "https://github.com/o/r/issues/1"}'
  blocker 3 COMPLETED
  next_step
  [ "$(field .step)" = stop ]
  [[ "$(field .reason)" == *"child of https://github.com/o/r/issues/1"* ]] || return 1
}

@test "a body with no list of Expected behavior stops the run" {
  body=$'## Background\n\n- something'
  blocker 3 COMPLETED
  next_step
  [ "$(field .step)" = stop ]
  [[ "$(field .reason)" == *"Expected behavior"* ]] || return 1
}

@test "an open repair stops the run and is named" {
  blocker 3 COMPLETED
  repair 5 open
  next_step
  [ "$(field .step)" = stop ]
  [[ "$(field .reason)" == *"issues/5 is still open"* ]] || return 1
}

@test "with no VERIFICATION.md on main the step is to write it, even when the clone holds an uncommitted one" {
  remove_guide_from_main
  echo draft >VERIFICATION.md
  blocker 3 COMPLETED
  next_step
  [ "$(field .step)" = guide ]
  [ "$(field .existing)" = null ]
}

@test "an open Issue that already writes the guide is reused" {
  remove_guide_from_main
  blocker 3 COMPLETED
  open_guide_issue 7 MEMBER
  next_step
  [ "$(field .step)" = guide ]
  [ "$(field .existing)" = https://github.com/o/r/issues/7 ]
}

@test "a guide Issue opened by someone without write access is not reused" {
  remove_guide_from_main
  blocker 3 COMPLETED
  open_guide_issue 7 NONE
  next_step
  [ "$(field .step)" = guide ]
  [ "$(field .existing)" = null ]
}

# --- after the first run ---

@test "when the first run saw every behavior hold, the step is to close" {
  blocker 3 COMPLETED
  next_step holds,holds
  [ "$(field .step)" = close ]
}

@test "when the first run saw a behavior missing or could not observe it, the step is a second run and nothing else" {
  blocker 3 COMPLETED
  next_step holds,missing
  [ "$(field .step)" = verify-again ]
  next_step unobserved,holds
  [ "$(field .step)" = verify-again ]
}

# --- after the second run ---

@test "when the second run saw the missing behavior hold, the step is to close with both results" {
  blocker 3 COMPLETED
  next_step holds,missing holds,holds
  [ "$(field .step)" = close ]
  [ "$(field '.behaviors[1].results | join(" ")')" = "missing holds" ]
}

@test "when a behavior that held first is missing in the second run, no behavior failed twice and the step is to close" {
  blocker 3 COMPLETED
  next_step holds,missing missing,holds
  [ "$(field .step)" = close ]
}

@test "a behavior that failed twice becomes the only one in the repair" {
  blocker 3 COMPLETED
  next_step holds,missing holds,missing
  [ "$(field .step)" = repair ]
  [ "$(field '.failed | map(.text) | join("|")')" = '`greet` alone exits 2' ]
  [ "$(field '.repairs | length')" -eq 0 ]
}

@test "a behavior neither run observed to hold is a repair, whether missing or unobserved" {
  blocker 3 COMPLETED
  next_step unobserved,missing unobserved,unobserved
  [ "$(field .step)" = repair ]
  [ "$(field '.failed | length')" -eq 2 ]
}

@test "after one merged repair the next repair links it" {
  blocker 3 COMPLETED
  repair 5 COMPLETED
  next_step holds,missing holds,missing
  [ "$(field .step)" = repair ]
  [ "$(field '.repairs | join(" ")')" = https://github.com/o/r/issues/5 ]
}

@test "after two merged repairs the step is to ask the repository's owner" {
  blocker 3 COMPLETED
  repair 5 COMPLETED
  repair 6 COMPLETED
  next_step holds,missing holds,missing
  [ "$(field .step)" = ask ]
  [ "$(field .mention)" = o ]
  [ "$(field '.repairs | length')" -eq 2 ]
}

@test "in an organization's repository the question mentions the Issue's author" {
  repo_owner='{"__typename": "Organization", "login": "o"}'
  blocker 3 COMPLETED
  repair 5 COMPLETED
  repair 6 COMPLETED
  next_step missing,holds missing,holds
  [ "$(field .step)" = ask ]
  [ "$(field .mention)" = writer ]
}

@test "a repair closed as not planned and an Issue that only quotes the marker are not counted as merged repairs" {
  blocker 3 COMPLETED 'It writes `<!-- feature-verify:repair -->` into the body'
  repair 5 COMPLETED
  repair 6 NOT_PLANNED
  next_step holds,missing holds,missing
  [ "$(field .step)" = repair ]
}

@test "a Verification Issue closed during the run stops it before anything is written" {
  state=CLOSED
  blocker 3 COMPLETED
  next_step holds,missing holds,missing
  [ "$(field .step)" = stop ]
}

# --- refused input and unreadable state ---

@test "results that do not match the behaviors are refused" {
  blocker 3 COMPLETED
  next_step holds
  [ "${status}" -eq 2 ]
  [ -z "${output}" ]
  next_step holds,passed
  [ "${status}" -eq 2 ]
  next_step holds,missing holds
  [ "${status}" -eq 2 ]
}

@test "the Issue is accepted as a URL of this repository and refused as one of another" {
  blocker 3 COMPLETED
  issue_arg=https://github.com/O/r/issues/9 next_step
  [ "$(field .step)" = verify ]
  issue_arg=https://github.com/o/other/issues/9 next_step
  [ "${status}" -eq 2 ]
}

@test "more blockers than one read returns fail instead of hiding one" {
  blocker 3 COMPLETED
  more_blockers=1 next_step
  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}

@test "an unreadable Issue fails without a step" {
  blocker 3 COMPLETED
  issue_arg=8 next_step
  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
}
