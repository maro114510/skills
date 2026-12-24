#!/usr/bin/env bats
# Tests for pick.sh against a local repository with real worktrees. GitHub is faked: gh is a stub on PATH that
# prints the Issue and pull request pages written by the helpers below.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  target="${BATS_TEST_DIRNAME}/pick.sh"
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_PREFIX
  repo="${BATS_TEST_TMPDIR}/repo"
  git init -q -b main "${repo}"
  cd "${repo}" || return 1
  git config user.email t@example.invalid
  git config user.name t
  git config core.hooksPath /dev/null
  git commit -q --allow-empty -m base
  git remote add origin https://github.com/o/r.git
  issues="${BATS_TEST_TMPDIR}/issues.jsonl"
  prs="${BATS_TEST_TMPDIR}/prs.jsonl"
  discussions="${BATS_TEST_TMPDIR}/discussions.jsonl"
  : >"${issues}"
  : >"${prs}"
  : >"${discussions}"
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
  fake_gh
}

# Fakes gh api graphql: the Issue query gets one page holding every issue() node, viewer me, the pull
# request query one page holding every pr() node, and the Discussion query one page holding every discussion()
# node, or fails while the file discussions-unreadable exists. Any other call fails, so a write would fail the test.
fake_gh() {
  cat >"${BATS_TEST_TMPDIR}/bin/gh" <<EOF
#!/usr/bin/env bash
[ "\$1 \$2" = "api graphql" ] || { echo "unexpected gh call: \$*" >&2; exit 1; }
case "\$*" in
*"owner=o"*"repo=r"*) ;;
*) echo "unexpected repository: \$*" >&2; exit 1 ;;
esac
case "\$*" in
*"discussions("*)
  [ ! -e "${BATS_TEST_TMPDIR}/discussions-unreadable" ] || { echo "cannot read Discussions" >&2; exit 1; }
  jq -sc '{data: {repository: {discussions: {pageInfo: {hasNextPage: false, endCursor: null}, nodes: .}}}}' "${discussions}" ;;
*"pullRequests("*) jq -sc '{data: {repository: {pullRequests: {pageInfo: {hasNextPage: false, endCursor: null}, nodes: .}}}}' "${prs}" ;;
*"issues("*) jq -sc '{data: {viewer: {login: "me"}, repository: {issues: {pageInfo: {hasNextPage: false, endCursor: null}, nodes: .}}}}' "${issues}" ;;
*) echo "unexpected query: \$*" >&2; exit 1 ;;
esac
EOF
  chmod +x "${BATS_TEST_TMPDIR}/bin/gh"
}

# Adds open Issue $1 titled $2. Options set its relations:
#   --blocked-by <n>:<OPEN|CLOSED>  an Issue that blocks it
#   --blocks <n>                    an open Issue it blocks
#   --parent <n>:<completed>/<total> its Epic and that Epic's progress
#   --subs <completed>/<total>      makes it an Epic with that progress
#   --assignee <login>              an assignee
#   --branch <name>                 a branch GitHub links to it
#   --more <connection>             GitHub holds one more node of that connection than the read returns
# Every connection's totalCount matches its nodes unless --more says otherwise, and every node carries the URL
# the real query returns.
issue() {
  local num="$1" title="$2" blocked='[]' blocks='[]' parent=null subs='{"total":0,"completed":0}' assignees='[]' branches='[]' more=''
  shift 2
  while [ $# -gt 0 ]; do
    case "$1" in
    --blocked-by) blocked="$(jq -c --arg n "${2%%:*}" --arg s "${2#*:}" '. + [{number: ($n | tonumber), title: ("Blocker " + $n), state: $s, url: ("https://github.com/o/r/issues/" + $n)}]' <<<"${blocked}")" ;;
    --blocks) blocks="$(jq -c --argjson n "$2" '. + [{number: $n, state: "OPEN"}]' <<<"${blocks}")" ;;
    --parent)
      parent="$(jq -nc --argjson n "${2%%:*}" --argjson c "$(cut -d: -f2 <<<"$2" | cut -d/ -f1)" --argjson t "${2##*/}" \
        '{number: $n, title: ("Epic " + ($n | tostring)), url: ("https://github.com/o/r/issues/" + ($n | tostring)), subIssuesSummary: {completed: $c, total: $t}}')"
      ;;
    --subs) subs="$(jq -nc --argjson c "${2%/*}" --argjson t "${2#*/}" '{completed: $c, total: $t}')" ;;
    --assignee) assignees="$(jq -c --arg l "$2" '. + [{login: $l}]' <<<"${assignees}")" ;;
    --branch) branches="$(jq -c --arg b "$2" '. + [{ref: {name: $b}}]' <<<"${branches}")" ;;
    --more) more="$2" ;;
    *)
      echo "unknown issue option $1" >&2
      return 1
      ;;
    esac
    shift 2
  done
  jq -nc --argjson n "${num}" --arg t "${title}" --argjson blocked "${blocked}" --argjson blocks "${blocks}" \
    --argjson parent "${parent}" --argjson subs "${subs}" --argjson assignees "${assignees}" --argjson branches "${branches}" \
    --arg more "${more}" \
    '{number: $n, title: $t, url: ("https://github.com/o/r/issues/" + ($n | tostring)), body: ("Body of " + $t),
      assignees: {nodes: $assignees}, parent: $parent, subIssuesSummary: $subs,
      blockedBy: {nodes: $blocked}, blocking: {nodes: $blocks}, linkedBranches: {nodes: $branches}}
     | reduce ("assignees", "blockedBy", "blocking", "linkedBranches") as $c (.;
         .[$c].totalCount = (.[$c].nodes | length) + (if $c == $more then 1 else 0 end))' >>"${issues}"
}

# Adds open pull request $1 titled $2 from branch $3 with checks $4 (SUCCESS, FAILURE, PENDING, or none).
# Options: --draft, --closes <n>, --review <APPROVED|CHANGES_REQUESTED|REVIEW_REQUIRED>, --author <login> (default me),
# and --more-closes, which makes GitHub hold one more closing Issue than the read returns; otherwise totalCount matches
# the closing Issues read.
pr() {
  local num="$1" title="$2" branch="$3" checks="$4" draft=false closes='[]' review=null author=me more=0 rollup
  shift 4
  while [ $# -gt 0 ]; do
    case "$1" in
    --draft)
      draft=true
      shift
      ;;
    --closes)
      closes="$(jq -c --argjson n "$2" '. + [{number: $n}]' <<<"${closes}")"
      shift 2
      ;;
    --review)
      review="\"$2\""
      shift 2
      ;;
    --author)
      author="$2"
      shift 2
      ;;
    --more-closes)
      more=1
      shift
      ;;
    *)
      echo "unknown pr option $1" >&2
      return 1
      ;;
    esac
  done
  if [ "${checks}" = none ]; then rollup=null; else rollup="{\"state\":\"${checks}\"}"; fi
  jq -nc --argjson n "${num}" --arg t "${title}" --arg b "${branch}" --argjson draft "${draft}" --argjson closes "${closes}" \
    --argjson review "${review}" --arg author "${author}" --argjson rollup "${rollup}" --argjson more "${more}" \
    '{number: $n, title: $t, url: ("https://github.com/o/r/pull/" + ($n | tostring)), body: ("Body of " + $t),
      isDraft: $draft, author: {login: $author}, headRefName: $b, reviewDecision: $review,
      closingIssuesReferences: {totalCount: (($closes | length) + $more), nodes: $closes},
      commits: {nodes: [{commit: {statusCheckRollup: $rollup}}]}}' >>"${prs}"
}

# Adds open Discussion $1 titled $2, last updated at $3, in category $4.
# Options: --answered <true|false> makes the category answerable with that answer state; without it the category
# takes no answers.
discussion() {
  local num="$1" title="$2" updated="$3" category="$4" answered=null answerable=false
  shift 4
  while [ $# -gt 0 ]; do
    case "$1" in
    --answered)
      answered="$2"
      answerable=true
      shift 2
      ;;
    *)
      echo "unknown discussion option $1" >&2
      return 1
      ;;
    esac
  done
  jq -nc --argjson n "${num}" --arg t "${title}" --arg u "${updated}" --arg c "${category}" \
    --argjson answered "${answered}" --argjson answerable "${answerable}" \
    '{number: $n, title: $t, url: ("https://github.com/o/r/discussions/" + ($n | tostring)), body: ("Body of " + $t),
      updatedAt: $u, isAnswered: $answered, category: {name: $c, isAnswerable: $answerable}}' >>"${discussions}"
}

# Checks out branch $1 in a new worktree at $2.
worktree_on() {
  git -C "${repo}" worktree add -q -b "$1" "$2"
}

canonical() {
  (cd "$1" && pwd -P)
}

field() {
  jq -cr "$1" <<<"${output}"
}

expect() {
  if [ "$1" != "$2" ]; then
    echo "expected [$2], got [$1]; output: ${output}" >&2
    return 1
  fi
}

@test "an Issue blocked by an open Issue is listed as blocked with its blocker, and never under next" {
  issue 10 "Blocked work" --blocked-by 11:OPEN
  issue 11 "Blocker work" --blocks 10
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '[.blocked[] | {number, blockedBy}]')" '[{"number":10,"blockedBy":[{"number":11,"title":"Blocker 11","url":"https://github.com/o/r/issues/11"}]}]'
  expect "$(field '[.next[].number]')" '[11]'
}

@test "an Issue blocked while already in progress in a worktree still never appears under next" {
  issue 10 "Blocked work" --blocked-by 11:OPEN --branch feat/issue-10-blocked
  issue 11 "Blocker work" --blocks 10
  worktree_on feat/issue-10-blocked "${BATS_TEST_TMPDIR}/wt10"
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '[.next[].number]')" '[11]'
  expect "$(field '[.blocked[].number]')" '[10]'
}

@test "an Issue whose only blocker is closed is listed under next" {
  issue 10 "Unblocked work" --blocked-by 9:CLOSED
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '[.next[].number]')" '[10]'
  expect "$(field '.blocked')" '[]'
}

@test "next ranks work in progress, then Issues that unblock more, then Epics with progress, then lower numbers" {
  issue 20 "Untouched Epic child" --parent 2:0/3
  issue 21 "Child of an Epic with progress" --parent 3:1/3
  issue 22 "Unblocks one" --blocks 40
  issue 23 "Unblocks two" --blocks 40 --blocks 41
  issue 24 "Has a worktree" --branch feat/issue-24-x
  issue 25 "Assigned to me" --assignee me
  issue 26 "Plain later"
  issue 19 "Plain earlier"
  issue 40 "Blocked A" --blocked-by 22:OPEN --blocked-by 23:OPEN
  issue 41 "Blocked B" --blocked-by 23:OPEN
  worktree_on feat/issue-24-x "${BATS_TEST_TMPDIR}/wt24"
  run bash "${target}" --limit 10
  expect "${status}" 0
  expect "$(field '[.next[].number]')" '[24,25,23,22,21,19,20,26]'
  expect "$(field '.next[0].inProgress')" true
  expect "$(field '.next[2].unblocks')" 2
  expect "$(field '.next[4].epic')" '{"number":3,"title":"Epic 3","url":"https://github.com/o/r/issues/3","completed":1,"total":3}'
}

@test "an Epic that has sub-issues is listed in no group" {
  issue 30 "Epic itself" --subs 1/2
  issue 31 "Its child" --parent 30:1/2
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '[.owner[], .next[], .blocked[] | .number]')" '[31]'
}

@test "an Issue assigned only to someone else is left out of next" {
  issue 50 "Someone else's" --assignee other
  issue 51 "Shared" --assignee other --assignee me
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '[.next[].number]')" '[51]'
}

@test "a pull request with green or no checks waits on the owner, ready ones first, and its Issue leaves next" {
  issue 60 "Work with a draft PR"
  issue 61 "Work with a ready PR"
  pr 70 "Draft PR" feat/issue-60 SUCCESS --draft --closes 60
  pr 71 "Ready PR" feat/issue-61 none --closes 61
  pr 72 "Dependency bump" deps/x SUCCESS --review APPROVED
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '[.owner[] | {number, isDraft, checks, author, action, review, issues}]')" \
    '[{"number":71,"isDraft":false,"checks":null,"author":"me","action":"merge","review":null,"issues":[{"number":61,"title":"Work with a ready PR","url":"https://github.com/o/r/issues/61"}]},{"number":72,"isDraft":false,"checks":"SUCCESS","author":"me","action":"merge","review":"APPROVED","issues":[]},{"number":70,"isDraft":true,"checks":"SUCCESS","author":"me","action":"markReady","review":null,"issues":[{"number":60,"title":"Work with a draft PR","url":"https://github.com/o/r/issues/60"}]}]'
  expect "$(field '.next')" '[]'
}

@test "an owner pull request carries its author and next action, and review required is not called mergeable" {
  issue 65 "Needs review"
  issue 66 "Other author work"
  issue 67 "Draft work"
  pr 78 "Needs review" feat/issue-65 SUCCESS --review REVIEW_REQUIRED --closes 65
  pr 79 "Other author" fix/x SUCCESS --author other --closes 66
  pr 80 "Draft" feat/issue-67 SUCCESS --draft --closes 67
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '[.owner[] | {number, author, review, action, isDraft, checks}]')" \
    '[{"number":78,"author":"me","review":"REVIEW_REQUIRED","action":"review","isDraft":false,"checks":"SUCCESS"},{"number":79,"author":"other","review":null,"action":"merge","isDraft":false,"checks":"SUCCESS"},{"number":80,"author":"me","review":null,"action":"markReady","isDraft":true,"checks":"SUCCESS"}]'
}

@test "blockers, an Epic, and a linked Issue carry their URLs for links" {
  issue 1 "Blocker"
  issue 2 "Blocked" --blocked-by 1:OPEN --parent 3:1/2
  issue 3 "Epic" --subs 1/2
  issue 4 "Linked"
  pr 5 "Linked PR" feat/x SUCCESS --closes 4
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '.blocked[0].blockedBy[0] | {number, url}')" '{"number":1,"url":"https://github.com/o/r/issues/1"}'
  expect "$(field '.blocked[0].epic | {number, url}')" '{"number":3,"url":"https://github.com/o/r/issues/3"}'
  expect "$(field '.owner[0].issues[0] | {number, url}')" '{"number":4,"url":"https://github.com/o/r/issues/4"}'
}

@test "a pull request with changes requested does not wait on the owner, and its Issue stays in progress under next" {
  issue 62 "Work with requested changes"
  pr 73 "Needs fixes" feat/issue-62 SUCCESS --review CHANGES_REQUESTED --closes 62
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '.owner')" '[]'
  expect "$(field '[.next[] | {number, inProgress, pr: .pr.number}]')" '[{"number":62,"inProgress":true,"pr":73}]'
}

@test "a pull request with failing checks puts its Issue in progress under next with the checks state" {
  issue 63 "Plain"
  issue 64 "Work with a red PR"
  pr 74 "Red PR" feat/issue-64 FAILURE --closes 64
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '.owner')" '[]'
  expect "$(field '[.next[] | {number, inProgress, checks: .pr.checks}]')" '[{"number":64,"inProgress":true,"checks":"FAILURE"},{"number":63,"inProgress":false,"checks":null}]'
  expect "$(field '.next[0].pr | {number, title, url}')" '{"number":74,"title":"Red PR","url":"https://github.com/o/r/pull/74"}'
}

@test "a pull request with pending checks that closes no Issue is listed under next as a pull request in progress" {
  pr 75 "Unlinked PR" fix/x PENDING
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '[.next[] | {kind, number, inProgress, checks: .pr.checks}]')" '[{"kind":"pr","number":75,"inProgress":true,"checks":"PENDING"}]'
}

@test "a worktree with uncommitted changes on an Issue branch is attached to that Issue as dirty" {
  issue 80 "Local work"
  worktree_on fix/issue-80-local "${BATS_TEST_TMPDIR}/wt80"
  touch "${BATS_TEST_TMPDIR}/wt80/new-file"
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '.next[0].worktrees')" "[{\"path\":\"$(canonical "${BATS_TEST_TMPDIR}/wt80")\",\"branch\":\"fix/issue-80-local\",\"dirty\":true}]"
  expect "$(field '.local')" '[]'
}

@test "a worktree on a pull request's head branch is attached to that pull request" {
  pr 76 "Ready PR" chore/tidy SUCCESS
  worktree_on chore/tidy "${BATS_TEST_TMPDIR}/wt76"
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '.owner[0].worktrees')" "[{\"path\":\"$(canonical "${BATS_TEST_TMPDIR}/wt76")\",\"branch\":\"chore/tidy\",\"dirty\":false}]"
}

@test "a dirty worktree that matches no open Issue or pull request is listed as local state, and a clean one is not" {
  worktree_on feat/issue-90-gone "${BATS_TEST_TMPDIR}/dirty"
  worktree_on feat/clean "${BATS_TEST_TMPDIR}/clean"
  echo change >"${BATS_TEST_TMPDIR}/dirty/file"
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '.local')" "[{\"path\":\"$(canonical "${BATS_TEST_TMPDIR}/dirty")\",\"branch\":\"feat/issue-90-gone\",\"dirty\":true}]"
}

@test "a worktree whose directory was deleted without git worktree remove is skipped, and the pick still prints" {
  issue 95 "Stale worktree"
  worktree_on feat/issue-95-stale "${BATS_TEST_TMPDIR}/stale"
  rm -rf "${BATS_TEST_TMPDIR}/stale"
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '.next[0].worktrees')" '[]'
  expect "$(field '.local')" '[]'
}

@test "a locked worktree whose directory was deleted is skipped, and the pick still prints" {
  issue 96 "Stale locked worktree"
  worktree_on feat/issue-96-stale-locked "${BATS_TEST_TMPDIR}/stale-locked"
  git -C "${repo}" worktree lock "${BATS_TEST_TMPDIR}/stale-locked"
  rm -rf "${BATS_TEST_TMPDIR}/stale-locked"
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '.next[0].worktrees')" '[]'
  expect "$(field '.local')" '[]'
}

@test "a worktree that exists but whose status cannot be read exits 1 naming its path" {
  worktree_on feat/broken "${BATS_TEST_TMPDIR}/broken"
  echo "gitdir: ${BATS_TEST_TMPDIR}/nowhere" >"${BATS_TEST_TMPDIR}/broken/.git"
  run bash "${target}"
  expect "${status}" 1
  expect "$(grep -c 'cannot read the status of .*/broken$' <<<"${output}")" 1
}

@test "the limit cuts next and blocked and reports how many each group holds" {
  issue 1 "A"
  issue 2 "B"
  issue 3 "C"
  issue 4 "D"
  issue 5 "E" --blocked-by 1:OPEN
  issue 6 "F" --blocked-by 1:OPEN
  run bash "${target}" --limit 2
  expect "${status}" 0
  expect "$(field '[.next[].number]')" '[1,2]'
  expect "$(field '.nextTotal')" 4
  expect "$(field '[.blocked[].number]')" '[5,6]'
  expect "$(field '.blockedTotal')" 2
}

@test "without a limit, next holds the first three items" {
  issue 1 "A"
  issue 2 "B"
  issue 3 "C"
  issue 4 "D"
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '[.next[].number]')" '[1,2,3]'
}

@test "an item carries its title, URL, and body so it can be explained without opening GitHub" {
  issue 7 "Explainable"
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '.next[0] | {kind, title, url, body}')" '{"kind":"issue","title":"Explainable","url":"https://github.com/o/r/issues/7","body":"Body of Explainable"}'
  expect "$(field '.repo')" o/r
}

@test "an Issue with more blockers, blocked Issues, or linked branches than one read returns exits 1 naming it" {
  local connection
  for connection in blockedBy blocking linkedBranches; do
    : >"${issues}"
    issue 1 "Fine"
    issue 2 "Too many" --more "${connection}"
    run bash "${target}"
    expect "${status}" 1
    expect "$(grep -c 'Issue 2 ' <<<"${output}")" 1
  done
}

@test "with --discussions, open Discussions are listed least recently updated first with their category and answer state" {
  discussion 3 "Older idea" 2026-11-01T00:00:00Z Ideas
  discussion 1 "Newest question" 2026-11-05T00:00:00Z Q\&A --answered false
  discussion 2 "Answered question" 2026-11-03T00:00:00Z Q\&A --answered true
  run bash "${target}" --discussions
  expect "${status}" 0
  expect "$(field '[.discussions[] | {kind, number, category, answered, updatedAt}]')" \
    '[{"kind":"discussion","number":3,"category":"Ideas","answered":null,"updatedAt":"2026-11-01T00:00:00Z"},{"kind":"discussion","number":2,"category":"Q&A","answered":true,"updatedAt":"2026-11-03T00:00:00Z"},{"kind":"discussion","number":1,"category":"Q&A","answered":false,"updatedAt":"2026-11-05T00:00:00Z"}]'
  expect "$(field '.discussions[0] | {title, url, body}')" '{"title":"Older idea","url":"https://github.com/o/r/discussions/3","body":"Body of Older idea"}'
  expect "$(field '.discussionsTotal')" 3
}

@test "the limit cuts discussions in either flag order and discussionsTotal counts them all" {
  discussion 3 "C" 2026-11-03T00:00:00Z Ideas
  discussion 1 "A" 2026-11-01T00:00:00Z Ideas
  discussion 2 "B" 2026-11-02T00:00:00Z Ideas
  run bash "${target}" --limit 2 --discussions
  expect "${status}" 0
  expect "$(field '[.discussions[].number]')" '[1,2]'
  expect "$(field '.discussionsTotal')" 3
  run bash "${target}" --discussions --limit 1
  expect "${status}" 0
  expect "$(field '[.discussions[].number]')" '[1]'
}

@test "with --discussions, Discussions updated at the same time are listed by the lower number first" {
  discussion 2 "Second" 2026-11-01T00:00:00Z Ideas
  discussion 1 "First" 2026-11-01T00:00:00Z Ideas
  run bash "${target}" --discussions
  expect "${status}" 0
  expect "$(field '[.discussions[].number]')" '[1,2]'
}

@test "without --discussions, Discussions are not read and the output has no discussions group" {
  issue 1 "A"
  discussion 2 "Idea" 2026-11-01T00:00:00Z Ideas
  touch "${BATS_TEST_TMPDIR}/discussions-unreadable"
  run bash "${target}"
  expect "${status}" 0
  expect "$(field '[has("discussions"), has("discussionsTotal")]')" '[false,false]'
}

@test "with --discussions, a Discussion read that fails exits 1" {
  touch "${BATS_TEST_TMPDIR}/discussions-unreadable"
  run bash "${target}" --discussions
  expect "${status}" 1
  expect "$(grep -c 'cannot read the open Discussions' <<<"${output}")" 1
}

@test "a pull request that closes more Issues than one read returns exits 1 naming it" {
  issue 1 "Closed by the PR beyond the read"
  pr 77 "Closes many" feat/many SUCCESS --closes 2 --more-closes
  run bash "${target}"
  expect "${status}" 1
  expect "$(grep -c 'pull request 77 ' <<<"${output}")" 1
}

@test "a GitHub read that fails exits 1" {
  printf '#!/usr/bin/env bash\nexit 1\n' >"${BATS_TEST_TMPDIR}/bin/gh"
  run bash "${target}"
  expect "${status}" 1
}

@test "an origin that is not on GitHub exits 2" {
  git -C "${repo}" remote set-url origin https://example.invalid/o/r.git
  run bash "${target}"
  expect "${status}" 2
}

@test "an invalid limit exits 2" {
  run bash "${target}" --limit 0
  expect "${status}" 2
}
