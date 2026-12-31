#!/usr/bin/env bats
# Tests for create-linked-pr.sh, in two layers.
#
# - The closing lines of a body are read and rewritten by the script's own function, called directly on many bodies.
# - The rest runs the whole script with testdata/fake-gh.sh and testdata/fake-git.sh as gh and git.
#   One run makes about ten gh calls, so a test asserts every fact its run shows.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup_file() {
  export bin="${BATS_FILE_TMPDIR}/bin"
  mkdir "${bin}"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-gh.sh" "${bin}/gh"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-git.sh" "${bin}/git"
}

setup() {
  target="${BATS_TEST_DIRNAME}/create-linked-pr.sh"
  url=https://github.com/o/r/pull/7
  export STUB_DIR="${BATS_TEST_TMPDIR}"
  out=""
  rc=0
}

# Shows the script's output when a test fails, because bats prints nothing of a bare assertion.
teardown() {
  [ -n "${BATS_TEST_COMPLETED:-}" ] || echo "exit=${rc} output=${out}" >&3
}

invoke() {
  rc=0
  out="$(PATH="${bin}:${PATH}" LINK_POLL_ATTEMPTS=3 LINK_POLL_INTERVAL=0 bash "${target}" "$@" 2>&1)" || rc=$?
}

# create <body> [<argument>...]: creates a PR with the body, without a final newline.
create() {
  printf '%s' "$1" >"${STUB_DIR}/input_body"
  invoke --title t --body-file "${STUB_DIR}/input_body" "${@:2}"
}

# Each check compares in the shell, because a case makes up to ten of them.
has_line() { [[ $'\n'"${out}"$'\n' == *$'\n'"$1"$'\n'* ]]; }
lacks() { [[ "${out}" != *"$1"* ]]; }
called() { grep -q -- "$1" "${STUB_DIR}/log" 2>/dev/null; }
not_called() { ! called "$1"; }
created_line() { [[ $'\n'"$(<"${STUB_DIR}/created_body")"$'\n' == *$'\n'"$1"$'\n'* ]]; }

# --- the closing lines of a body ---

# reads <what> <body> <wanted> [<n>:<open count>...]: fails unless closing lists the wanted Issues, separated by spaces, or, with
# pairs, rewrites the body to the wanted one.
reads() {
  local got
  printf '%s\n' "$2" >"${BATS_TEST_TMPDIR}/closing_body"
  if [ $# -gt 3 ]; then
    got="$(closing "${BATS_TEST_TMPDIR}/closing_body" rewrite "${*:4}")"
  else
    got="$(closing "${BATS_TEST_TMPDIR}/closing_body" | tr '\n' ' ')"
    got="${got% }"
  fi
  [ "${got}" = "$3" ] || {
    printf '%s\nwanted: %s\ngot: %s\n' "$1" "$3" "${got}"
    return 1
  }
}

@test "closing lines are read outside code blocks and comments as GitHub reads them" {
  eval "$(sed -n '/^closing() {$/,/^}$/p' "${target}")"
  reads "no keyword" "Just a change." ""
  reads "every keyword variant on its own line" $'Fixes #1\ncloses: #2\nRESOLVED #3' "1 2 3"
  reads "leading zeros" "Closes #012" 12
  reads "a fenced and an inline keyword" $'```\nCloses #40\n```\nThis also closes #41 in prose.' ""
  reads "a shorter fence quoted in a longer block" $'````md\n```\nCloses #40\n```\n````\nCloses #12' 12
  reads "only a bare fence of the same character ends a block" \
    $'```\n~~~\n```sh\nCloses #40\n``` \nCloses #12\n~~~ a`b\n```\nCloses #41\n~~~~\nCloses #13' "12 13"
  reads "a line of code that starts with three backticks opens no block" $'```x``` is code\nCloses #12' 12
  reads "a comment" $'<!-- Name the issue, such as\nCloses #12\n\n```\n-->\n<!-- one line -->\nCloses #13' 13
  reads "a comment mark inside a block, inside a line, or in indented code hides nothing" \
    $'```\n<!--\n```\nCloses #12\nWrite `<!--` here\nCloses #13\n\n    <!-- code\n\nCloses #14' "12 13 14"
}

@test "the closing line of an issue with open sub-issues becomes Related, except in code blocks and comments" {
  eval "$(sed -n '/^closing() {$/,/^}$/p' "${target}")"
  reads "leading zeros" "Closes #012" "Related #12 (3 open sub-issues remain)" 12:3
  reads "a block that quotes another fence" $'```\n~~~\nCloses #12\n```\nCloses #12' \
    $'```\n~~~\nCloses #12\n```\nRelated #12 (2 open sub-issues remain)' 12:2
  reads "a comment" $'<!-- Name the issue, such as\nCloses #12\n\n```\n-->\nCloses #12\n<!-- one line -->\nCloses #13' \
    $'<!-- Name the issue, such as\nCloses #12\n\n```\n-->\nRelated #12 (2 open sub-issues remain)\n<!-- one line -->\nCloses #13' 12:2
}

# --- creating ---

@test "a PR without a closing line prints only its URL, links nothing, and gets the marker after a blank line" {
  create "Just a change."

  [ "${rc}" -eq 0 ]
  [ "${out}" = "${url}" ]
  [ "$(cat "${STUB_DIR}/created_body")" = $'Just a change.\n\n<!-- created-by: create-pr -->' ]
  not_called "api graphql"
}

@test "a closing line is linked and confirmed once a later poll shows it, the assignee is set, and the browser opens" {
  # The pre-link read and the first poll both miss.
  echo 2 >"${STUB_DIR}/lag"

  create $'Body\n\nCloses #12' --assignee @me --web

  [ "${rc}" -eq 0 ]
  has_line "${url}"
  has_line "LINKED #12"
  called "i=I_12"
  called "addCloseIssueReferences(input: {issueId: \$i, pullRequestIds: \[\$p\]})"
  # Nothing is configured, and origin is the target repository.
  called "POST .*/pulls .*head=feat-x .*base=main"
  created_line "Closes #12"
  grep -qx -- "api -X PATCH repos/{owner}/{repo}/issues/7 -f assignees\[\]=me --silent" "${STUB_DIR}/meta"
  called "pr view ${url} --web"
}

@test "only the issue with open sub-issues is rewritten to Related and left unlinked" {
  echo 2 >"${STUB_DIR}/open.12"

  create $'Closes #12\nCloses #13'

  [ "${rc}" -eq 0 ]
  created_line "Related #12 (2 open sub-issues remain)"
  created_line "Closes #13"
  has_line "NOTICE: #12 has 2 open sub-issues; rewrote to Related #12"
  not_called "i=I_12"
  has_line "LINKED #13"
  lacks "LINKED #12"
}

@test "on a non-default base from gh-merge-base, Closes stays unlinked, open sub-issues are rewritten, and a marker is not added twice" {
  echo develop >"${STUB_DIR}/merge-base.feat-x"
  echo 1 >"${STUB_DIR}/open.13"

  create $'Closes #12\nCloses #13\n\n<!-- created-by: create-pr -->'

  [ "${rc}" -eq 0 ]
  called "POST .*/pulls .*base=develop"
  created_line "Closes #12"
  created_line "Related #13 (1 open sub-issues remain)"
  [ "$(grep -c -- "<!-- created-by: create-pr -->" "${STUB_DIR}/created_body")" -eq 1 ]
  not_called "api graphql"
  has_line "NOTICE: base develop is not the default branch main; kept Closes #12 unlinked"
}

@test "gh-merge-base is read from the --head branch, and a branch in another owner's fork is named with its owner" {
  echo develop >"${STUB_DIR}/merge-base.feat-y"
  echo "git@github.com:fork/r.git" >"${STUB_DIR}/origin_url"

  create "Closes #12" --head feat-y

  [ "${rc}" -eq 0 ]
  called "POST .*/pulls .*head=fork:feat-y .*base=develop"
  not_called "api graphql"
}

@test "pr-owner's pushed --repo --base --head --draft call creates and links the PR with the body on stdin" {
  # pr-owner pushes HEAD:refs/heads/<branch> itself, then runs this exact shape from its worktree.
  echo develop >"${STUB_DIR}/merge-base.feat-y"

  invoke --repo o/r --base main --head feat-y --draft --title t --body-file - <<<$'From stdin\nCloses #12'

  [ "${rc}" -eq 0 ]
  has_line "${url}"
  has_line "LINKED #12"
  created_line "From stdin"
  called "^api -X POST repos/o/r/pulls .*head=feat-y .*base=main .*draft=true"
}

@test "an unknown option or a missing body file exits 2 without creating the PR" {
  invoke --title t
  [ "${rc}" -eq 2 ]
  create "Closes #12" --assignee @me --label bug
  [ "${rc}" -eq 2 ]
  create Summary --owner orchestrate-epic
  [ "${rc}" -eq 2 ]
  not_called "api -X POST"
}

@test "a head that origin lacks or holds at an older commit exits 4 without creating the PR" {
  echo 2222222222222222222222222222222222222222 >"${STUB_DIR}/remote.feat-x"
  touch "${STUB_DIR}/no_remote.feat-y"

  create "Closes #12"
  [ "${rc}" -eq 4 ]
  grep -q "^NOT_PUSHED" <<<"${out}"
  create "Closes #12" --head feat-y
  [ "${rc}" -eq 4 ]
  grep -q "^NOT_PUSHED" <<<"${out}"
  not_called "POST .*/pulls "
}

@test "an issue that cannot be read, on any base, exits 2 with gh's reason before creating the PR" {
  echo 5 >"${STUB_DIR}/missing"

  create "Closes #5" --base develop
  [ "${rc}" -eq 2 ]
  has_line "ISSUE_NOT_FOUND #5: gh: Not Found (HTTP 404)"

  # A failed sub-issue read stops too, instead of skipping the guard.
  touch "${STUB_DIR}/subs_fail"
  create "Closes #12"
  [ "${rc}" -eq 2 ]
  has_line "ISSUE_NOT_FOUND #12: HTTP 502: Bad Gateway"
  not_called "POST .*/pulls "
}

@test "a rejected creation exits 1 without linking" {
  touch "${STUB_DIR}/create_fail"

  create "Closes #12"

  [ "${rc}" -eq 1 ]
  grep -q "already exists" <<<"${out}"
  not_called "api graphql"
}

# --- after the PR exists ---

@test "a link that never appears exits 3 also with a conflict, and a --link rerun exits 3 and names the issue again" {
  touch "${STUB_DIR}/link_noop"
  echo false >"${STUB_DIR}/mergeable"

  create "Closes #12"

  [ "${rc}" -eq 3 ]
  has_line "${url}"
  has_line "LINK_MISSING #12"
  has_line "WARN: ${url} conflicts with its base main"

  # result.md shows the last run's LINK_MISSING lines, so the rerun must name each issue still unlinked.
  cp "${STUB_DIR}/created_body" "${STUB_DIR}/body"
  invoke --link "${url}"
  [ "${rc}" -eq 3 ]
  has_line "LINK_MISSING #12"
}

@test "a PR that cannot be read after its creation exits 3 and its merge state is said to be not known yet" {
  touch "${STUB_DIR}/pr_view_fail"

  create "Closes #12"

  [ "${rc}" -eq 3 ]
  has_line "${url}"
  has_line "LINK_MISSING #12"
  has_line "NOTICE: not known yet whether ${url} conflicts with its base main"
}

@test "a conflict GitHub computes only by the second read is warned about once, and the PR is linked with exit 0" {
  printf '\nfalse\n' >"${STUB_DIR}/mergeable"

  create "Closes #12"

  [ "${rc}" -eq 0 ]
  has_line "LINKED #12"
  has_line "WARN: ${url} conflicts with its base main"
  [ "$(grep -c "conflicts with" <<<"${out}")" -eq 1 ]
}

@test "a merge state that stays unknown is said to be not known yet after the bounded reads" {
  echo >"${STUB_DIR}/mergeable"

  create "Just a change."

  [ "${rc}" -eq 0 ]
  has_line "${url}"
  has_line "NOTICE: not known yet whether ${url} conflicts with its base main"
  [ "$(grep -c -- "--jq .mergeable" "${STUB_DIR}/log")" -eq 5 ]
}

@test "a failed assignee update and a failing browser still exit 0 with the PR created and linked" {
  touch "${STUB_DIR}/meta_fail" "${STUB_DIR}/web_fail"

  create "Closes #12" --assignee octocat --web

  [ "${rc}" -eq 0 ]
  has_line "${url}"
  has_line "LINKED #12"
  has_line "WARN: could not set assignees on ${url}: gh: Validation Failed (HTTP 422)"
  called "pr view ${url} --web"
}

@test "an unresolvable @me warns, updates nothing on the PR, and exits 0, and under a GitHub App it warns nothing" {
  touch "${STUB_DIR}/user_fail"
  create "Just a change." --assignee @me
  [ "${rc}" -eq 0 ]
  has_line "${url}"
  has_line "WARN: could not resolve @me to assign ${url}: gh: Resource not accessible by integration (HTTP 403)"

  touch "${STUB_DIR}/app"
  create "Just a change." --assignee @me
  [ "${rc}" -eq 0 ]
  has_line "${url}"
  lacks WARN
  not_called "api -X PATCH repos/{owner}/{repo}/issues/"
}

@test "with GraphQL exhausted, creating and --link both say that linking was skipped, and exit 0" {
  touch "${STUB_DIR}/gql_exhausted"

  create $'Body\nCloses #12' --web

  [ "${rc}" -eq 0 ]
  has_line "${url}"
  created_line "Closes #12"
  has_line "NOTICE: GraphQL rate limit exhausted; skipped linking #12"
  lacks LINK

  echo "Closes #12" >"${STUB_DIR}/body"
  invoke --link 7
  [ "${rc}" -eq 0 ]
  has_line "NOTICE: GraphQL rate limit exhausted; skipped linking #12"
}

# --- --link on an existing PR ---

@test "--link adds only missing references and rewrites an issue with open sub-issues, without a marker" {
  printf 'Closes #12\nCloses #13\nCloses #14\n' >"${STUB_DIR}/body"
  echo 12 >"${STUB_DIR}/refs"
  echo 4 >"${STUB_DIR}/open.14"

  invoke --link 7

  [ "${rc}" -eq 0 ]
  not_called "POST .*/pulls "
  not_called "i=I_12"
  called "i=I_13"
  not_called "i=I_14"
  has_line "LINKED #12"
  has_line "LINKED #13"
  has_line "NOTICE: #14 has 4 open sub-issues; rewrote to Related #14"
  [ "$(cat "${STUB_DIR}/edited_body")" = $'Closes #12\nCloses #13\nRelated #14 (4 open sub-issues remain)' ]
}

@test "--link on a non-default base links nothing and still rewrites open sub-issues" {
  printf 'Closes #12\nCloses #13\n' >"${STUB_DIR}/body"
  echo develop >"${STUB_DIR}/base"
  echo 2 >"${STUB_DIR}/open.13"

  invoke --link 7

  [ "${rc}" -eq 0 ]
  not_called "api graphql"
  has_line "NOTICE: base develop is not the default branch main; nothing linked"
  grep -qxF "Related #13 (2 open sub-issues remain)" "${STUB_DIR}/edited_body"
}
