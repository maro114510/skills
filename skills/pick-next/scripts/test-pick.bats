#!/usr/bin/env bats
# Tests for pick.sh, in two layers.
#
# - The rules that group and order the work are run as pick.jq holds them, on many sets of facts in one jq start.
# - The rest runs the whole script against a local repository with real worktrees, with testdata/fake-gh.sh as gh.
# - testdata/nodes.jq builds GitHub's Issues, pull requests, and Discussions for both.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup_file() {
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_PREFIX
  export files="${BATS_FILE_TMPDIR}"
  mkdir "${files}/bin"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-gh.sh" "${files}/bin/gh"
  git init -q --template= -b main "${files}/repo"
  git -C "${files}/repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m base
  git -C "${files}/repo" remote add origin https://github.com/o/r.git
}

setup() {
  target="${BATS_TEST_DIRNAME}/pick.sh"
  nodes="${BATS_TEST_DIRNAME}/testdata/nodes.jq"
}

# --- the rules ---

# Reads a jq list of cases from stdin and fails naming each fact that is not the one wanted.
#
# - A case is {name, in, want}. in holds what pick.sh collects, where a field left out is empty and the limit is 3.
# - want is a list of [the value got, the value wanted], where the value got is written as a jq filter on the output,
#   with the output as `pick`, such as [(pick | .nextTotal), 4]. So a case is written as a function body: case(name; in; pairs).
picks() {
  local program="${BATS_TEST_TMPDIR}/program.jq"
  {
    cat "${nodes}"
    echo 'def pick_jq:'
    cat "${BATS_TEST_DIRNAME}/pick.jq"
    # shellcheck disable=SC2016 # The variables are jq's.
    echo ';
      def case($name; $in; pairs):
        # Collected, so a pick that gives no answer, or two, is a failure and not a case that leaves the comparison.
        [{repo: "o/r", viewer: "me", limit: 3, issues: [], prs: [], worktrees: [], discussions: null} + $in | pick_jq]
        | if length != 1 then "\($name): \(length) answers" else .[0] | [pairs] | if length == 0 then "\($name): nothing was compared" else .[] end end
        | select(type == "string" or .[0] != .[1]) | if type == "string" then . else "\($name): got \(.[0] | tojson), wanted \(.[1] | tojson)" end;'
    cat
  } >"${program}"
  run jq -nr -f "${program}"
  [ "${status}:${output}" = "0:" ] || {
    printf 'exit %s\n%s\n' "${status}" "${output}"
    return 1
  }
}

@test "an Issue is blocked by its open blockers, and next holds the others in order" {
  picks <<'JQ'
case("an open blocker"; {issues: [issue(10; "Blocked work"; {blocked_by: [[11, "OPEN"]]}), issue(11; "Blocker work"; {blocks: [10]})]};
  [[.blocked[] | {number, blockedBy}], [{number: 10, blockedBy: [{number: 11, title: "Blocker 11", url: issue_url(11)}]}]],
  [[.next[].number], [11]]),
case("an open blocker of work already in progress in a worktree";
  {issues: [issue(10; "Blocked work"; {blocked_by: [[11, "OPEN"]], branches: ["feat/issue-10-blocked"]}), issue(11; "Blocker work"; {blocks: [10]})],
    worktrees: [{path: "/wt10", branch: "feat/issue-10-blocked", dirty: false}]};
  [[.next[].number], [11]], [[.blocked[].number], [10]]),
case("a closed blocker"; {issues: [issue(10; "Unblocked work"; {blocked_by: [[9, "CLOSED"]]})]};
  [[.next[].number], [10]], [.blocked, []]),
case("work in progress, then Issues that unblock more, then Epics with progress, then lower numbers";
  {limit: 10, worktrees: [{path: "/wt24", branch: "feat/issue-24-x", dirty: false}], issues: [
    issue(20; "Untouched Epic child"; {parent: [2, 0, 3]}),
    issue(21; "Child of an Epic with progress"; {parent: [3, 1, 3]}),
    issue(22; "Unblocks one"; {blocks: [40]}),
    issue(23; "Unblocks two"; {blocks: [40, 41]}),
    issue(24; "Has a worktree"; {branches: ["feat/issue-24-x"]}),
    issue(25; "Assigned to me"; {assignees: ["me"]}),
    issue(26; "Plain later"),
    issue(19; "Plain earlier"),
    issue(40; "Blocked A"; {blocked_by: [[22, "OPEN"], [23, "OPEN"]]}),
    issue(41; "Blocked B"; {blocked_by: [[23, "OPEN"]]})]};
  [[.next[].number], [24, 25, 23, 22, 21, 19, 20, 26]],
  [.next[0].inProgress, true],
  [.next[2].unblocks, 2],
  [.next[4].epic, {number: 3, title: "Epic 3", url: issue_url(3), completed: 1, total: 3}]),
case("an Epic that has sub-issues"; {issues: [issue(30; "Epic itself"; {subs: [1, 2]}), issue(31; "Its child"; {parent: [30, 1, 2]})]};
  [[.owner[], .next[], .blocked[] | .number], [31]]),
case("an Issue assigned only to someone else";
  {issues: [issue(50; "Someone else's"; {assignees: ["other"]}), issue(51; "Shared"; {assignees: ["other", "me"]})]};
  [[.next[].number], [51]]),
case("what an item carries, so it can be explained without opening GitHub"; {issues: [issue(7; "Explainable")]};
  [(.next[0] | {kind, title, url, body}), {kind: "issue", title: "Explainable", url: issue_url(7), body: "Body of Explainable"}], [.repo, "o/r"])
JQ
}

@test "a pull request with green or no checks waits on the owner, and any other keeps its work in progress under next" {
  picks <<'JQ'
case("ready ones first, and their Issues leave next";
  {issues: [issue(60; "Work with a draft PR"), issue(61; "Work with a ready PR")], prs: [
    pr(70; "Draft PR"; "feat/issue-60"; "SUCCESS"; {draft: true, closes: [60]}),
    pr(71; "Ready PR"; "feat/issue-61"; null; {closes: [61]}),
    pr(72; "Dependency bump"; "deps/x"; "SUCCESS"; {review: "APPROVED"})]};
  [[.owner[] | {number, isDraft, checks, author, action, review, issues}], [
    {number: 71, isDraft: false, checks: null, author: "me", action: "merge", review: null, issues: [{number: 61, title: "Work with a ready PR", url: issue_url(61)}]},
    {number: 72, isDraft: false, checks: "SUCCESS", author: "me", action: "merge", review: "APPROVED", issues: []},
    {number: 70, isDraft: true, checks: "SUCCESS", author: "me", action: "markReady", review: null, issues: [{number: 60, title: "Work with a draft PR", url: issue_url(60)}]}]],
  [.next, []]),
case("review required is not called mergeable, and another author is named";
  {issues: [issue(65; "Needs review"), issue(66; "Other author work"), issue(67; "Draft work")], prs: [
    pr(78; "Needs review"; "feat/issue-65"; "SUCCESS"; {review: "REVIEW_REQUIRED", closes: [65]}),
    pr(79; "Other author"; "fix/x"; "SUCCESS"; {author: "other", closes: [66]}),
    pr(80; "Draft"; "feat/issue-67"; "SUCCESS"; {draft: true, closes: [67]})]};
  [[.owner[] | {number, author, review, action, isDraft, checks}], [
    {number: 78, author: "me", review: "REVIEW_REQUIRED", action: "review", isDraft: false, checks: "SUCCESS"},
    {number: 79, author: "other", review: null, action: "merge", isDraft: false, checks: "SUCCESS"},
    {number: 80, author: "me", review: null, action: "markReady", isDraft: true, checks: "SUCCESS"}]]),
case("blockers, an Epic, and a linked Issue carry their URLs for links";
  {issues: [issue(1; "Blocker"), issue(2; "Blocked"; {blocked_by: [[1, "OPEN"]], parent: [3, 1, 2]}), issue(3; "Epic"; {subs: [1, 2]}), issue(4; "Linked")],
    prs: [pr(5; "Linked PR"; "feat/x"; "SUCCESS"; {closes: [4]})]};
  [(.blocked[0].blockedBy[0] | {number, url}), {number: 1, url: issue_url(1)}],
  [(.blocked[0].epic | {number, url}), {number: 3, url: issue_url(3)}],
  [(.owner[0].issues[0] | {number, url}), {number: 4, url: issue_url(4)}]),
case("changes requested";
  {issues: [issue(62; "Work with requested changes")], prs: [pr(73; "Needs fixes"; "feat/issue-62"; "SUCCESS"; {review: "CHANGES_REQUESTED", closes: [62]})]};
  [.owner, []], [[.next[] | {number, inProgress, pr: .pr.number}], [{number: 62, inProgress: true, pr: 73}]]),
case("failing checks";
  {issues: [issue(63; "Plain"), issue(64; "Work with a red PR")], prs: [pr(74; "Red PR"; "feat/issue-64"; "FAILURE"; {closes: [64]})]};
  [.owner, []],
  [[.next[] | {number, inProgress, checks: .pr.checks}], [{number: 64, inProgress: true, checks: "FAILURE"}, {number: 63, inProgress: false, checks: null}]],
  [(.next[0].pr | {number, title, url}), {number: 74, title: "Red PR", url: "https://github.com/o/r/pull/74"}]),
case("pending checks on a pull request that closes no Issue"; {prs: [pr(75; "Unlinked PR"; "fix/x"; "PENDING"; {})]};
  [[.next[] | {kind, number, inProgress, checks: .pr.checks}], [{kind: "pr", number: 75, inProgress: true, checks: "PENDING"}]])
JQ
}

@test "a worktree is attached to the Issue its branch names or the pull request of its branch, and only a dirty one of neither is local" {
  picks <<'JQ'
def wt($path; $branch; $dirty): {path: $path, branch: $branch, dirty: $dirty};
case("an Issue branch GitHub does not link"; {issues: [issue(80; "Local work")], worktrees: [wt("/wt80"; "fix/issue-80-local"; true)]};
  [.next[0].worktrees, [wt("/wt80"; "fix/issue-80-local"; true)]], [.local, []]),
case("a pull request's head branch"; {prs: [pr(76; "Ready PR"; "chore/tidy"; "SUCCESS"; {})], worktrees: [wt("/wt76"; "chore/tidy"; false)]};
  [.owner[0].worktrees, [wt("/wt76"; "chore/tidy"; false)]]),
case("no open Issue or pull request"; {worktrees: [wt("/dirty"; "feat/issue-90-gone"; true), wt("/clean"; "feat/clean"; false)]};
  [.local, [wt("/dirty"; "feat/issue-90-gone"; true)]])
JQ
}

@test "the limit cuts next, blocked, and discussions, and each total counts them all" {
  picks <<'JQ'
case("next and blocked"; {limit: 2, issues: [issue(1; "A"), issue(2; "B"), issue(3; "C"), issue(4; "D"),
    issue(5; "E"; {blocked_by: [[1, "OPEN"]]}), issue(6; "F"; {blocked_by: [[1, "OPEN"]]}), issue(7; "G"; {blocked_by: [[1, "OPEN"]]})]};
  [[.next[].number], [1, 2]], [.nextTotal, 4], [[.blocked[].number], [5, 6]], [.blockedTotal, 3]),
case("discussions, the least recently updated first";
  {limit: 2, discussions: [discussion(3; "C"; 3; "Ideas"; null), discussion(1; "A"; 1; "Ideas"; null), discussion(2; "B"; 2; "Ideas"; null)]};
  [[.discussions[].number], [1, 2]], [.discussionsTotal, 3]),
case("discussions with their category and answer state";
  {discussions: [discussion(3; "Older idea"; 1; "Ideas"; null), discussion(1; "Newest question"; 5; "Q&A"; false), discussion(2; "Answered question"; 3; "Q&A"; true)]};
  [[.discussions[] | {kind, number, category, answered, updatedAt}], [
    {kind: "discussion", number: 3, category: "Ideas", answered: null, updatedAt: "2026-11-01T00:00:00Z"},
    {kind: "discussion", number: 2, category: "Q&A", answered: true, updatedAt: "2026-11-03T00:00:00Z"},
    {kind: "discussion", number: 1, category: "Q&A", answered: false, updatedAt: "2026-11-05T00:00:00Z"}]],
  [(.discussions[0] | {title, url, body}), {title: "Older idea", url: "https://github.com/o/r/discussions/3", body: "Body of Older idea"}],
  [.discussionsTotal, 3]),
case("discussions updated at the same time, the lower number first";
  {discussions: [discussion(2; "Second"; 1; "Ideas"; null), discussion(1; "First"; 1; "Ideas"; null)]};
  [[.discussions[].number], [1, 2]]),
case("discussions that were not read"; {}; [[has("discussions"), has("discussionsTotal")], [false, false]])
JQ
}

# --- the whole script ---

# in_repo <github>: enters a copy of the repository, where GitHub holds the Issues, prs, and discussions of the jq object. A kind left
# out, or null, cannot be read, except that Issues and prs left out are none.
in_repo() {
  local kind
  cp -R "${files}/repo" "${BATS_TEST_TMPDIR}/repo"
  cd "${BATS_TEST_TMPDIR}/repo" || return 1
  export FAKE_GH="${BATS_TEST_TMPDIR}"
  jq -nc "$(<"${nodes}")"' {issues: [], prs: []} + '"$1"' | .issues, .prs, .discussions' |
    for kind in issues prs discussions; do
      IFS= read -r list
      [ "${list}" = null ] || printf '%s\n' "${list}" >"${FAKE_GH}/${kind}.json"
    done
}

pick() {
  PATH="${files}/bin:${PATH}" run bash "${target}" "$@"
}

# Checks out branch $1 in a new worktree named $2, and prints the path pick.sh gives it.
worktree_on() {
  git worktree add -q -b "$1" "${BATS_TEST_TMPDIR}/$2" && (cd "${BATS_TEST_TMPDIR}/$2" && pwd -P)
}

# expect <exit> [<filter> <wanted>]...: fails unless pick.sh exited with the code and each filter gives the JSON wanted.
expect() {
  local got
  [ "${status}" -eq "$1" ] || {
    printf 'exit %s, wanted %s: %s\n' "${status}" "$1" "${output}"
    return 1
  }
  shift
  while [ $# -gt 0 ]; do
    got="$(jq -c "$1" <<<"${output}")"
    [ "${got}" = "$2" ] || {
      printf '%s: got [%s], wanted [%s]; output: %s\n' "$1" "${got}" "$2" "${output}"
      return 1
    }
    shift 2
  done
}

@test "by default next holds three items, worktrees whose directory is gone are skipped, and Discussions are not read" {
  local wt1 dirty
  in_repo '{issues: [issue(1; "A"), issue(2; "B"), issue(3; "C"), issue(4; "D")], prs: [pr(5; "Ready"; "feat/x"; "SUCCESS"; {})], discussions: null}'
  wt1="$(worktree_on feat/issue-1-x wt1)"
  touch "${wt1}/new-file"
  dirty="$(worktree_on feat/issue-90-gone dirty)"
  echo change >"${dirty}/file"
  worktree_on feat/clean clean
  # git marks a deleted worktree as prunable, except a locked one.
  worktree_on feat/issue-2-stale stale
  rm -rf "${BATS_TEST_TMPDIR}/stale"
  worktree_on feat/issue-3-locked locked
  git worktree lock "${BATS_TEST_TMPDIR}/locked"
  rm -rf "${BATS_TEST_TMPDIR}/locked"

  pick

  expect 0 '[.next[] | [.number, .worktrees]]' "[[1,[{\"path\":\"${wt1}\",\"branch\":\"feat/issue-1-x\",\"dirty\":true}]],[2,[]],[3,[]]]" \
    '[.owner[].number]' '[5]' \
    '.local' "[{\"path\":\"${dirty}\",\"branch\":\"feat/issue-90-gone\",\"dirty\":true}]" \
    '[.repo, .viewer]' '["o/r","me"]' \
    'has("discussions")' false
}

@test "--limit and --discussions work in either order" {
  in_repo '{discussions: [discussion(3; "C"; 3; "Ideas"; null), discussion(1; "A"; 1; "Ideas"; null), discussion(2; "B"; 2; "Ideas"; null)]}'

  pick --limit 2 --discussions
  expect 0 '[.discussions[].number]' '[1,2]' .discussionsTotal 3

  pick --discussions --limit 1
  expect 0 '[.discussions[].number]' '[1]'
}

@test "a worktree that exists but whose status cannot be read exits 1 naming its path" {
  in_repo '{}'
  worktree_on feat/broken broken
  echo "gitdir: ${BATS_TEST_TMPDIR}/nowhere" >"${BATS_TEST_TMPDIR}/broken/.git"

  pick

  expect 1
  grep -q 'cannot read the status of .*/broken$' <<<"${output}"
}

@test "an Issue or a pull request with more relations than one read returns exits 1 naming it" {
  local connection
  in_repo '{prs: [pr(77; "Closes many"; "feat/many"; "SUCCESS"; {closes: [2], more_closes: true})]}'
  pick
  expect 1
  grep -q 'pull request 77 ' <<<"${output}"

  for connection in blockedBy blocking linkedBranches; do
    jq -nc "$(<"${nodes}")"' [issue(1; "Fine"), issue(2; "Too many"; {more: "'"${connection}"'"})]' >"${FAKE_GH}/issues.json"
    pick
    expect 1
    grep -q 'Issue 2 ' <<<"${output}"
  done
}

@test "a GitHub read that fails exits 1" {
  in_repo '{}'
  pick --discussions
  expect 1
  grep -q 'cannot read the open Discussions' <<<"${output}"

  rm "${FAKE_GH}/prs.json"
  pick
  expect 1
  rm "${FAKE_GH}/issues.json"
  pick
  expect 1
}

@test "an origin that is not on GitHub and an invalid limit exit 2" {
  in_repo '{}'
  pick --limit 0
  expect 2
  git remote set-url origin https://example.invalid/o/r.git
  pick
  expect 2
}
