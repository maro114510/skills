#!/usr/bin/env bats
# Tests for create-linked-pr.sh, using a stub `gh` CLI on PATH.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# So each mid-test `[[ ]]` ends in `|| false`, which fails it on every bash.

setup() {
  target="${BATS_TEST_DIRNAME}/create-linked-pr.sh"
  bin="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "${bin}"
  make_stubs
  out=""
  rc=0
}

# Shows the script's output when a test fails, because bats prints nothing of a bare assertion.
teardown() {
  [ -n "${BATS_TEST_COMPLETED:-}" ] || echo "exit=${rc} output=${out}" >&3
}

# Stub state files in $STUB_DIR:
# - default, base, body: repo default branch, PR base and PR body
# - missing: issue numbers that do not exist
# - open.<n>: open sub-issue count of issue <n>, 0 when absent
# - subs_fail: reading the issue fails for a reason other than its absence
# - created_body, edited_body: body sent when creating or editing the PR
# - meta: the call that set the PR's assignees
# - create_fail, pr_view_fail, link_noop, web_fail, meta_fail, user_fail: force that failure
# - refs: linked issue numbers. lag: reads that still return the old list
# - gql_exhausted: every GraphQL call fails on the rate limit
# - mergeable: the PR's mergeable answers, one line per read with the last one repeating, true when absent; an empty line is null
# - app: gh acts as a GitHub App installation, which cannot read its user but can list its installation's repositories
# The script must use REST wherever REST can do the job, so a GraphQL-only subcommand that has a REST equivalent always fails here.
make_stubs() {
  cat >"${bin}/gh" <<'STUB'
#!/usr/bin/env bash
d="${STUB_DIR}"
printf '%s\n' "$*" >>"${d}/log"
args=" $* "
limited() {
  echo "GraphQL: API rate limit already exceeded for user ID 1." >&2
  exit 1
}
body_arg() { # destination file; copies the file named by a body=@<path> argument
  local a
  for a in "${@:2}"; do [[ "${a}" == body=@* ]] && cp "${a#body=@}" "$1"; done
  return 0
}
case "${args}" in
*" api graphql "*)
  [[ -f "${d}/gql_exhausted" ]] && limited
  issue=""
  for a in "$@"; do [[ "${a}" == i=I_* ]] && issue="${a#i=I_}"; done
  [[ -f "${d}/link_noop" ]] || echo "${issue}" >>"${d}/pending"
  echo '{"data":{"addCloseIssueReferences":{"issue":{"number":'"${issue}"'}}}}'
  ;;
*" pr view "*"--web"*)
  [[ -f "${d}/web_fail" ]] && {
    echo "could not open a browser" >&2
    exit 1
  }
  ;;
*" pr view "*"closingIssuesReferences"*)
  [[ -f "${d}/gql_exhausted" ]] && limited
  lag="$(cat "${d}/lag" 2>/dev/null || echo 0)"
  if [[ "${lag}" -gt 0 ]]; then
    echo $((lag - 1)) >"${d}/lag"
  elif [[ -f "${d}/pending" ]]; then
    cat "${d}/pending" >>"${d}/refs"
    rm -f "${d}/pending"
  fi
  cat "${d}/refs" 2>/dev/null
  ;;
*" pr create "* | *" pr edit "* | *" pr view "* | *" issue view "* | *" repo view "*) limited ;;
*" api installation/repositories"*)
  [[ -f "${d}/app" ]] || {
    echo "gh: You must authenticate with an installation access token in order to list repositories. (HTTP 403)" >&2
    exit 1
  }
  echo '{"total_count":1}'
  ;;
*" api user "*)
  [[ -f "${d}/user_fail" || -f "${d}/app" ]] && {
    echo "gh: Resource not accessible by integration (HTTP 403)" >&2
    exit 1
  }
  echo me
  ;;
*" api -X POST "*"/pulls "*)
  if [[ -f "${d}/create_fail" ]]; then
    echo '{"message":"Validation Failed","errors":[{"message":"A pull request already exists for o:x."}]}'
    echo "gh: Validation Failed (HTTP 422)" >&2
    exit 1
  fi
  body_arg "${d}/created_body" "$@"
  printf '7\thttps://github.com/o/r/pull/7\n'
  ;;
*" api -X PATCH "*"/pulls/"*) body_arg "${d}/edited_body" "$@" ;;
*" api -X PATCH "*"/issues/"*)
  [[ -f "${d}/meta_fail" ]] && {
    echo "gh: Validation Failed (HTTP 422)" >&2
    exit 1
  }
  printf '%s\n' "$*" >"${d}/meta"
  ;;
*" api "*"/pulls/"*)
  case "${args}" in
  *".base.ref"*) cat "${d}/base" 2>/dev/null || echo main ;;
  *".body"*) cat "${d}/body" ;;
  *)
    [[ -f "${d}/pr_view_fail" ]] && {
      echo "gh: Not Found (HTTP 404)" >&2
      exit 1
    }
    case "${args}" in
    *".mergeable"*)
      if [[ -f "${d}/mergeable" ]]; then
        head -n 1 "${d}/mergeable"
        if [[ "$(wc -l <"${d}/mergeable")" -gt 1 ]]; then sed -i.bak 1d "${d}/mergeable"; fi
      else
        echo true
      fi
      ;;
    *) echo PR_7 ;;
    esac
    ;;
  esac
  ;;
*" api "*"/issues/"*)
  for a in "$@"; do [[ "${a}" == repos/*/issues/* ]] && n="${a##*/}"; done
  if grep -qx -- "${n}" "${d}/missing" 2>/dev/null; then
    echo "gh: Not Found (HTTP 404)" >&2
    exit 1
  elif [[ -f "${d}/subs_fail" ]]; then
    echo "HTTP 502: Bad Gateway" >&2
    exit 1
  fi
  printf 'I_%s\t%s\n' "${n}" "$(cat "${d}/open.${n}" 2>/dev/null || echo 0)"
  ;;
*" api repos/"*) printf '%s\to\n' "$(cat "${d}/default" 2>/dev/null || echo main)" ;;
*)
  echo "stub gh: unexpected call: $*" >&2
  exit 99
  ;;
esac
STUB
  chmod +x "${bin}/gh"
  
  # git stub: current branch from $STUB_DIR/current, gh-merge-base per branch from $STUB_DIR/merge-base.<branch>.
  # Local HEAD is $LOCAL_SHA. The remote tip of <branch> is $STUB_DIR/remote.<branch>, else $LOCAL_SHA, as if pushed;
  # $STUB_DIR/no_remote.<branch> means origin has no such branch. origin's URL is $STUB_DIR/origin_url, else the o/r repository.
  # Each call is logged to $STUB_DIR/git_log.
  cat >"${bin}/git" <<'STUB'
#!/usr/bin/env bash
d="${STUB_DIR}"
local_sha=1111111111111111111111111111111111111111
printf '%s\n' "$*" >>"${d}/git_log"
case "$*" in
"branch --show-current") cat "${d}/current" 2>/dev/null || echo feat-x ;;
"config --get branch."*".gh-merge-base")
  b="${3#branch.}"
  cat "${d}/merge-base.${b%.gh-merge-base}" 2>/dev/null || exit 1
  ;;
"rev-parse HEAD") echo "${local_sha}" ;;
"remote get-url origin") cat "${d}/origin_url" 2>/dev/null || echo "https://github.com/o/r.git" ;;
"ls-remote origin refs/heads/"*)
  b="${3#refs/heads/}"
  [[ -f "${d}/no_remote.${b}" ]] && exit 0
  printf '%s\trefs/heads/%s\n' "$(cat "${d}/remote.${b}" 2>/dev/null || echo "${local_sha}")" "${b}"
  ;;
*) exit 1 ;;
esac
STUB
  chmod +x "${bin}/git"
}

# stub_state <body>: fresh stub state with <body> as the PR body.
stub_state() {
  STUB_DIR="$(mktemp -d "${BATS_TEST_TMPDIR}/stub.XXXXXX")"
  export STUB_DIR
  printf '%s\n' "$1" >"${STUB_DIR}/input_body"
}

invoke() {
  rc=0
  out="$(PATH="${bin}:${PATH}" LINK_POLL_ATTEMPTS=3 LINK_POLL_INTERVAL=0 bash "${target}" "$@" 2>&1)" || rc=$?
}

invoke_stdin() { # stdin text, args...
  local input="$1"
  shift
  rc=0
  out="$(printf '%s\n' "${input}" | PATH="${bin}:${PATH}" LINK_POLL_ATTEMPTS=3 LINK_POLL_INTERVAL=0 bash "${target}" "$@" 2>&1)" || rc=$?
}

create() { invoke --title "t" --body-file "${STUB_DIR}/input_body" "$@"; }

has_line() { grep -qx -- "$1" <<<"${out}"; }
called() { grep -q -- "$1" "${STUB_DIR}/log" 2>/dev/null; }
refute_line() { ! has_line "$1"; }
refute_called() { ! called "$1"; }

@test "no keyword creates the PR without linking" {
  stub_state "Just a change."
  create
  [ "${rc}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  refute_called "api graphql"
}

@test "single Closes is linked and confirmed" {
  stub_state $'Body\n\nCloses #12'
  create
  [ "${rc}" -eq 0 ]
  has_line "LINKED #12"
  called "i=I_12"
  called "addCloseIssueReferences(input: {issueId: \$i, pullRequestIds: \[\$p\]})"
}

@test "every keyword variant on its own line is linked" {
  stub_state $'Fixes #1\ncloses: #2\nRESOLVED #3'
  create
  [ "${rc}" -eq 0 ]
  for n in 1 2 3; do has_line "LINKED #${n}"; done
}

@test "fenced and inline keywords are ignored" {
  stub_state $'```\nCloses #40\n```\nThis also closes #41 in prose.'
  create
  [ "${rc}" -eq 0 ]
  refute_called "api graphql"
}

@test "a shorter fence quoted in a longer block does not end it" {
  stub_state $'````md\n```\nCloses #40\n```\n````\nCloses #12'
  create
  [ "${rc}" -eq 0 ]
  has_line "LINKED #12"
  refute_called "i=I_40"
}

@test "only a bare fence of the same character ends a block" {
  stub_state $'```\n~~~\n```sh\nCloses #40\n``` \nCloses #12\n~~~ a`b\n```\nCloses #41\n~~~~\nCloses #13'
  create
  [ "${rc}" -eq 0 ]
  has_line "LINKED #12"
  has_line "LINKED #13"
  refute_called "i=I_4"
}

@test "a line of code that starts with three backticks opens no block" {
  stub_state $'```x``` is code\nCloses #12'
  create
  [ "${rc}" -eq 0 ]
  has_line "LINKED #12"
}

@test "an issue with open sub-issues after a block that quotes another fence is still rewritten" {
  stub_state $'```\n~~~\nCloses #12\n```\nCloses #12'
  echo 2 >"${STUB_DIR}/open.12"
  create
  [ "${rc}" -eq 0 ]
  [ "$(head -n 5 "${STUB_DIR}/created_body")" = $'```\n~~~\nCloses #12\n```\nRelated #12 (2 open sub-issues remain)' ]
  refute_called "api graphql"
}

@test "keywords in an HTML comment are ignored and left as they were" {
  stub_state $'<!-- Name the issue, such as\nCloses #12\n\n```\n-->\nCloses #12\n<!-- one line -->\nCloses #13'
  echo 2 >"${STUB_DIR}/open.12"
  create
  [ "${rc}" -eq 0 ]
  [ "$(head -n 8 "${STUB_DIR}/created_body")" = $'<!-- Name the issue, such as\nCloses #12\n\n```\n-->\nRelated #12 (2 open sub-issues remain)\n<!-- one line -->\nCloses #13' ]
  has_line "LINKED #13"
  refute_called "i=I_12"
}

@test "a comment mark inside a block, inside a line, or in indented code hides nothing" {
  stub_state $'```\n<!--\n```\nCloses #12\nWrite `<!--` here\nCloses #13\n\n    <!-- code\n\nCloses #14'
  create
  [ "${rc}" -eq 0 ]
  has_line "LINKED #12"
  has_line "LINKED #13"
  has_line "LINKED #14"
}

@test "non-default base keeps Closes and skips linking" {
  stub_state $'Body\nCloses #12'
  create --base develop
  [ "${rc}" -eq 0 ]
  grep -qx "Closes #12" "${STUB_DIR}/created_body" 2>/dev/null
  ! grep -q "Related" "${STUB_DIR}/created_body" 2>/dev/null || false
  refute_called "api graphql"
  has_line "NOTICE: base develop is not the default branch main; kept Closes #12 unlinked"
}

@test "non-default base still rejects a missing issue" {
  stub_state $'Closes #5'
  echo 5 >"${STUB_DIR}/missing"
  create --base develop
  [ "${rc}" -eq 2 ]
  refute_called "POST .*/pulls "
}

@test "issue with open sub-issues is rewritten to Related" {
  stub_state $'Body\nCloses #12'
  echo 3 >"${STUB_DIR}/open.12"
  create
  [ "${rc}" -eq 0 ]
  grep -qx "Related #12 (3 open sub-issues remain)" "${STUB_DIR}/created_body" 2>/dev/null
  ! grep -q "Closes" "${STUB_DIR}/created_body" 2>/dev/null || false
  refute_called "api graphql"
  has_line "NOTICE: #12 has 3 open sub-issues; rewrote to Related #12"
}

@test "only the issue with open sub-issues is rewritten" {
  stub_state $'Closes #12\nCloses #13'
  echo 2 >"${STUB_DIR}/open.12"
  create
  [ "${rc}" -eq 0 ]
  grep -qx "Related #12 (2 open sub-issues remain)" "${STUB_DIR}/created_body" 2>/dev/null
  grep -qx "Closes #13" "${STUB_DIR}/created_body" 2>/dev/null
  refute_called "i=I_12"
  has_line "LINKED #13"
  refute_line "LINKED #12"
}

@test "open sub-issues are rewritten on a non-default base too" {
  stub_state $'Closes #12'
  echo 1 >"${STUB_DIR}/open.12"
  create --base develop
  [ "${rc}" -eq 0 ]
  grep -qx "Related #12 (1 open sub-issues remain)" "${STUB_DIR}/created_body" 2>/dev/null
  refute_called "api graphql"
}

@test "leading zeros do not dodge the sub-issue rewrite" {
  stub_state $'Closes #012'
  echo 3 >"${STUB_DIR}/open.12"
  create
  [ "${rc}" -eq 0 ]
  grep -qx "Related #12 (3 open sub-issues remain)" "${STUB_DIR}/created_body" 2>/dev/null
  refute_called "api graphql"
}

@test "a failed sub-issue query stops instead of skipping the guard" {
  stub_state $'Closes #12'
  touch "${STUB_DIR}/subs_fail"
  create
  [ "${rc}" -eq 2 ]
  refute_called "POST .*/pulls "
  has_line "ISSUE_NOT_FOUND #12: HTTP 502: Bad Gateway"
}

@test "missing issue exits 2 with gh's reason before creating the PR" {
  stub_state $'Closes #5'
  echo 5 >"${STUB_DIR}/missing"
  create
  [ "${rc}" -eq 2 ]
  refute_called "POST .*/pulls "
  has_line "ISSUE_NOT_FOUND #5: gh: Not Found (HTTP 404)"
}

@test "create failure exits 1 without linking" {
  stub_state $'Closes #12'
  touch "${STUB_DIR}/create_fail"
  create
  [ "${rc}" -eq 1 ]
  grep -q "already exists" <<<"${out}"
  refute_called "api graphql"
}

@test "link that never appears exits 3" {
  stub_state $'Closes #12'
  touch "${STUB_DIR}/link_noop"
  create
  [ "${rc}" -eq 3 ]
  has_line "LINK_MISSING #12"
  has_line "https://github.com/o/r/pull/7"
}

@test "--link rerun of a link that never appears exits 3 and names the issue again" {
  # result.md shows the last run's LINK_MISSING lines, so the rerun must name each issue still unlinked.
  stub_state $'Closes #12'
  touch "${STUB_DIR}/link_noop"
  create
  [ "${rc}" -eq 3 ]
  cp "${STUB_DIR}/created_body" "${STUB_DIR}/body"
  invoke --link https://github.com/o/r/pull/7
  [ "${rc}" -eq 3 ]
  has_line "LINK_MISSING #12"
}

@test "unreadable PR after creation exits 3" {
  stub_state $'Closes #12'
  touch "${STUB_DIR}/pr_view_fail"
  create
  [ "${rc}" -eq 3 ]
  has_line "LINK_MISSING #12"
}

@test "link appearing on a later poll succeeds" {
  # The pre-link read and the first poll both miss.
  stub_state $'Closes #12'
  echo 2 >"${STUB_DIR}/lag"
  create
  [ "${rc}" -eq 0 ]
  has_line "LINKED #12"
}

@test "--link adds only missing references on an existing PR" {
  stub_state ""
  printf 'Closes #12\nCloses #13\n' >"${STUB_DIR}/body"
  echo 12 >"${STUB_DIR}/refs"
  invoke --link 7
  [ "${rc}" -eq 0 ]
  refute_called "POST .*/pulls "
  refute_called "i=I_12"
  called "i=I_13"
  has_line "LINKED #12"
  has_line "LINKED #13"
}

@test "--link on a non-default base links nothing" {
  stub_state ""
  printf 'Closes #12\n' >"${STUB_DIR}/body"
  echo develop >"${STUB_DIR}/base"
  invoke --link 7
  [ "${rc}" -eq 0 ]
  refute_called "api graphql"
  grep -q "NOTICE: base develop is not the default branch main" <<<"${out}"
}

@test "--link rewrites an issue with open sub-issues in the PR body" {
  stub_state ""
  printf 'Closes #12\nCloses #13\n' >"${STUB_DIR}/body"
  echo 4 >"${STUB_DIR}/open.12"
  invoke --link 7
  [ "${rc}" -eq 0 ]
  refute_called "i=I_12"
  has_line "NOTICE: #12 has 4 open sub-issues; rewrote to Related #12"
  grep -qx "Related #12 (4 open sub-issues remain)" "${STUB_DIR}/edited_body" 2>/dev/null
  grep -qx "Closes #13" "${STUB_DIR}/edited_body" 2>/dev/null
  has_line "LINKED #13"
}

@test "--link on a non-default base still rewrites open sub-issues" {
  stub_state ""
  printf 'Closes #12\n' >"${STUB_DIR}/body"
  echo develop >"${STUB_DIR}/base"
  echo 2 >"${STUB_DIR}/open.12"
  invoke --link 7
  [ "${rc}" -eq 0 ]
  refute_called "api graphql"
  grep -qx "Related #12 (2 open sub-issues remain)" "${STUB_DIR}/edited_body" 2>/dev/null
}

@test "--body-file - reads the body from stdin" {
  stub_state ""
  invoke_stdin $'From stdin\nCloses #12' --title t --body-file -
  [ "${rc}" -eq 0 ]
  grep -qx "From stdin" "${STUB_DIR}/created_body" 2>/dev/null
  has_line "LINKED #12"
}

@test "a created PR's body ends with the create-pr marker line after a blank line" {
  stub_state $'Body\n\nCloses #12'
  create
  [ "${rc}" -eq 0 ]
  [ "$(tail -n 2 "${STUB_DIR}/created_body")" = $'\n<!-- created-by: create-pr -->' ]
  grep -qx "Closes #12" "${STUB_DIR}/created_body"
}

@test "a body file without a final newline still gets a blank line before the create-pr marker" {
  stub_state ""
  printf 'Body' >"${STUB_DIR}/input_body"
  create
  [ "${rc}" -eq 0 ]
  [ "$(cat "${STUB_DIR}/created_body")" = $'Body\n\n<!-- created-by: create-pr -->' ]
}

@test "a body that already ends with the create-pr marker gets no second one" {
  stub_state $'Body\n\n<!-- created-by: create-pr -->'
  create
  [ "${rc}" -eq 0 ]
  [ "$(grep -c -- "<!-- created-by: create-pr -->" "${STUB_DIR}/created_body")" -eq 1 ]
}

@test "--link rewriting an existing PR body adds no create-pr marker" {
  stub_state ""
  printf 'Closes #12\n' >"${STUB_DIR}/body"
  echo 2 >"${STUB_DIR}/open.12"
  invoke --link 7
  [ "${rc}" -eq 0 ]
  grep -qx "Related #12 (2 open sub-issues remain)" "${STUB_DIR}/edited_body"
  ! grep -q -- "created-by" "${STUB_DIR}/edited_body"
}

@test "gh-merge-base of the current branch is the base" {
  stub_state $'Closes #12'
  echo develop >"${STUB_DIR}/merge-base.feat-x"
  create
  [ "${rc}" -eq 0 ]
  grep -q -- "POST .*/pulls .*base=develop" "${STUB_DIR}/log"
  grep -qx "Closes #12" "${STUB_DIR}/created_body" 2>/dev/null
  refute_called "api graphql"
}

@test "gh-merge-base is read from the --head branch" {
  stub_state $'Closes #12'
  echo develop >"${STUB_DIR}/merge-base.feat-y"
  create --head feat-y
  [ "${rc}" -eq 0 ]
  grep -q -- "POST .*/pulls .*base=develop" "${STUB_DIR}/log"
  refute_called "api graphql"
}

@test "default branch is passed as --base when nothing is configured" {
  stub_state $'Closes #12'
  create
  [ "${rc}" -eq 0 ]
  grep -q -- "POST .*/pulls .*base=main" "${STUB_DIR}/log"
}

@test "missing --body-file exits 2" {
  stub_state ""
  invoke --title "t"
  [ "${rc}" -eq 2 ]
}

@test "remote branch at an older commit exits 4 without creating the PR" {
  older_sha=2222222222222222222222222222222222222222
  stub_state $'Closes #12'
  echo "${older_sha}" >"${STUB_DIR}/remote.feat-x"
  create
  [ "${rc}" -eq 4 ]
  grep -q "^NOT_PUSHED" <<<"${out}"
  refute_called "POST .*/pulls "
}

@test "--head branch missing on origin exits 4 without creating the PR" {
  stub_state $'Closes #12'
  touch "${STUB_DIR}/no_remote.feat-y"
  create --head feat-y
  [ "${rc}" -eq 4 ]
  grep -q "^NOT_PUSHED" <<<"${out}"
  refute_called "POST .*/pulls "
}

@test "--web opens the created PR in the browser" {
  stub_state $'Closes #12'
  create --web
  [ "${rc}" -eq 0 ]
  called "pr view https://github.com/o/r/pull/7 --web"
}

@test "a failing --web still exits 0 with the PR created and linked" {
  stub_state $'Closes #12'
  touch "${STUB_DIR}/web_fail"
  create --web
  [ "${rc}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  has_line "LINKED #12"
  called "pr view https://github.com/o/r/pull/7 --web"
}

@test "pr-owner's pushed --repo --base --head --draft call creates and links the PR" {
  # pr-owner pushes HEAD:refs/heads/<branch> itself, then runs this exact shape from its worktree.
  stub_state ""
  invoke_stdin $'Closes #12' --repo o/r --base main --head feat-y --draft --title t --body-file -
  [ "${rc}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  has_line "LINKED #12"
  grep -q -- "^api -X POST repos/o/r/pulls .*head=feat-y .*base=main .*draft=true" "${STUB_DIR}/log"
}

@test "GraphQL exhausted: creates the PR and says linking #12 was skipped" {
  stub_state $'Body\nCloses #12'
  touch "${STUB_DIR}/gql_exhausted"
  create --web
  [ "${rc}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  grep -qx "Closes #12" "${STUB_DIR}/created_body" 2>/dev/null
  has_line "NOTICE: GraphQL rate limit exhausted; skipped linking #12"
  ! grep -q "LINK" <<<"${out}" || false
}

@test "GraphQL exhausted: --link says linking #12 was skipped and exits 0" {
  stub_state ""
  printf 'Closes #12\n' >"${STUB_DIR}/body"
  touch "${STUB_DIR}/gql_exhausted"
  invoke --link 7
  [ "${rc}" -eq 0 ]
  has_line "NOTICE: GraphQL rate limit exhausted; skipped linking #12"
}

@test "--assignee @me is set on the created PR as the login" {
  stub_state $'Closes #12'
  create --assignee @me
  [ "${rc}" -eq 0 ]
  grep -qx -- "api -X PATCH repos/{owner}/{repo}/issues/7 -f assignees\[\]=me --silent" "${STUB_DIR}/meta" 2>/dev/null
}

@test "--label is an unknown option: exits 2 without creating a PR" {
  stub_state $'Closes #12'
  create --assignee @me --label bug
  [ "${rc}" -eq 2 ]
  refute_called "api -X POST"
}

@test "a failed assignee update warns and still exits 0 with the PR created and linked" {
  stub_state $'Closes #12'
  touch "${STUB_DIR}/meta_fail"
  create --assignee octocat
  [ "${rc}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  has_line "LINKED #12"
  grep -q "^WARN: could not set assignees on https://github.com/o/r/pull/7: gh: Validation Failed (HTTP 422)" <<<"${out}"
}

@test "an unresolvable @me warns, updates nothing on the PR, and exits 0" {
  stub_state $'Closes #12'
  touch "${STUB_DIR}/user_fail"
  create --assignee @me
  [ "${rc}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  has_line "WARN: could not resolve @me to assign https://github.com/o/r/pull/7: gh: Resource not accessible by integration (HTTP 403)"
  refute_called "api -X PATCH repos/{owner}/{repo}/issues/"
}

@test "@me under a GitHub App assigns nothing and warns nothing" {
  stub_state $'Closes #12'
  touch "${STUB_DIR}/app"
  create --assignee @me
  [ "${rc}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  ! grep -q "WARN" <<<"${out}" || false
  refute_called "api -X PATCH repos/{owner}/{repo}/issues/"
}

@test "origin in another owner's fork sends head as fork:feat-x" {
  stub_state $'Closes #12'
  echo "git@github.com:fork/r.git" >"${STUB_DIR}/origin_url"
  create
  [ "${rc}" -eq 0 ]
  grep -q -- "POST .*/pulls .*head=fork:feat-x " "${STUB_DIR}/log"
}

@test "origin in the target repository sends head as the bare branch" {
  stub_state $'Closes #12'
  create
  [ "${rc}" -eq 0 ]
  grep -q -- "POST .*/pulls .*head=feat-x " "${STUB_DIR}/log"
}

@test "--owner is an unknown option and is rejected before creating" {
  stub_state $'Summary'
  create --owner orchestrate-epic
  [ "${rc}" -eq 2 ]
  refute_called "POST .*/pulls "
}

@test "a new PR that conflicts with its base prints one WARN line and still exits 0" {
  stub_state $'Closes #12'
  echo false >"${STUB_DIR}/mergeable"
  create
  [ "${rc}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  has_line "LINKED #12"
  has_line "WARN: https://github.com/o/r/pull/7 conflicts with its base main"
  [ "$(grep -c "conflicts with" <<<"${out}")" -eq 1 ]
}

@test "a conflict keeps exit 3 when a link is also missing" {
  stub_state $'Closes #12'
  touch "${STUB_DIR}/link_noop"
  echo false >"${STUB_DIR}/mergeable"
  create
  [ "${rc}" -eq 3 ]
  has_line "LINK_MISSING #12"
  has_line "WARN: https://github.com/o/r/pull/7 conflicts with its base main"
}

@test "a conflict GitHub computes only by the second read is still warned about" {
  stub_state "Just a change."
  printf '\nfalse\n' >"${STUB_DIR}/mergeable"
  create
  [ "${rc}" -eq 0 ]
  has_line "WARN: https://github.com/o/r/pull/7 conflicts with its base main"
}

@test "a merge state that stays unknown is said to be not known yet after the bounded reads" {
  stub_state "Just a change."
  echo >"${STUB_DIR}/mergeable"
  create
  [ "${rc}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  has_line "NOTICE: not known yet whether https://github.com/o/r/pull/7 conflicts with its base main"
  [ "$(grep -c -- "--jq .mergeable" "${STUB_DIR}/log")" -eq 5 ]
}

@test "a new PR without a conflict prints only its URL" {
  stub_state "Just a change."
  echo true >"${STUB_DIR}/mergeable"
  create
  [ "${rc}" -eq 0 ]
  [ "${out}" = "https://github.com/o/r/pull/7" ]
}

@test "a failed merge state read leaves it not known yet and still exits 0 with the PR URL" {
  stub_state "Just a change."
  touch "${STUB_DIR}/pr_view_fail"
  create
  [ "${rc}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  has_line "NOTICE: not known yet whether https://github.com/o/r/pull/7 conflicts with its base main"
}
