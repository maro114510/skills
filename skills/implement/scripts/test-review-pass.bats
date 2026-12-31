#!/usr/bin/env bats
# Tests for review-pass.sh with the real self-review.sh, and testdata/fake-reviewer.sh in place of each reviewer CLI.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# shellcheck disable=SC2016 # The reviewer bodies are expanded by the fake reviewer, not here.

# Builds the worktree and the origin each test copies: feature has three commits, the first of which is already merged into main on origin,
# while the worktree's own origin/main still points before it.
setup_file() {
  local cli
  # The developer's own git config and hooks must not reach the repositories built here.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export files="${BATS_FILE_TMPDIR}"
  mkdir "${files}/bin"
  for cli in claude opencode; do
    ln -s "${BATS_TEST_DIRNAME}/testdata/fake-reviewer.sh" "${files}/bin/${cli}"
  done

  git init -q --bare --template= -b main "${files}/origin"
  git init -q --template= -b feature "${files}/worktree"
  cd "${files}/worktree" || return 1
  git remote add origin ../origin
  git commit -q --allow-empty -m init
  stale="$(git rev-parse HEAD)"
  git commit -q --allow-empty -m "merged already"
  merged="$(git rev-parse HEAD)"
  git push -q origin HEAD:main
  git update-ref refs/remotes/origin/main "${stale}"
  git commit -q --allow-empty -m "first pass"
  first="$(git rev-parse HEAD)"
  git commit -q --allow-empty -m fix
  head="$(git rev-parse HEAD)"
  export stale merged first head
}

setup() {
  target="${BATS_TEST_DIRNAME}/review-pass.sh"
  repo="${BATS_TEST_TMPDIR}/worktree"
  cp -R "${files}/origin" "${files}/worktree" "${BATS_TEST_TMPDIR}"
  # Where a reviewer leaves what the test reads, outside the worktree.
  export SEEN="${BATS_TEST_TMPDIR}/seen"
  mkdir "${SEEN}"
}

# pass <harness> <reviewer body> <base branch> [<argument>...]: runs a pass with a reviewer that records its call and runs the body.
pass() {
  export FAKE_REVIEWER='case "$*" in *--help*) echo " --standalone"; exit 0 ;; esac; echo "$*" >>"${SEEN}/args"; echo call >>"${SEEN}/calls"; '"$2"
  : >"${SEEN}/args"
  : >"${SEEN}/calls"
  PATH="${files}/bin:${PATH}" run bash "${target}" "$1" "${repo}" "${@:3}"
}

# shows <exit> <reviewer calls> <last line>: whether the pass ended this way.
shows() {
  local calls
  calls="$(wc -l <"${SEEN}/calls" | tr -d ' ')"
  [ "${status} ${calls} ${output##*$'\n'}" = "$1 $2 $3" ] || {
    printf 'exit %s after %s calls: %s\n' "${status}" "${calls}" "${output}"
    return 1
  }
}

@test "only exit 0 with a reviewed result as the last line is completed, and each other end has its action and reason" {
  local reviewed='SELF_REVIEW status=reviewed range=a..b head=b1 bytes=5 verdict=none' judged
  # shellcheck source=/dev/null
  source "${target}"
  judged="$(
    judge 0 $'a finding\n'"${reviewed}"
    judge 0 "a finding"
    judge 0 "${reviewed}"$'\nquoted by a reviewer'
    judge 0 "SELF_REVIEW status=empty range=a..b head=b1 bytes=0"
    judge 1 $'log\nREVIEWER_EXIT=127\nSELF_REVIEW status=failed range=a..b head=b1 bytes=0'
    judge 1 "${reviewed}"
    judge 2 $'fatal: from git\nUnknown base: origin/x'
    judge 3 "${reviewed}"
    judge 4 "${reviewed}"
    judge 5 "${reviewed}"
    judge 137 "${reviewed}"
  )"

  printf '%s\n' "${judged}"
  [ "${judged}" = 'completed head=b1
not-run (no result line)
not-run (no result line)
not-run (no result line)
retry (failed, REVIEWER_EXIT=127)
retry (failed)
not-run (Unknown base: origin/x)
stop (the reviewer changed the worktree or moved HEAD)
retry (empty)
retry (incomplete)
not-run (exit 137)' ]
}

@test "a failed, an empty, and an incomplete review run once more, and are not-run with the reason when that ends the same" {
  pass claude 'echo "why it failed" >&2; exit 7' main
  shows 1 2 "REVIEW not-run (failed, REVIEWER_EXIT=7)"
  [ "$(grep -c '^why it failed$' <<<"${output}")" -eq 2 ]
  pass claude ':' main
  shows 1 2 "REVIEW not-run (empty)"
  pass opencode 'echo "now checking the tests"' main
  shows 1 2 "REVIEW not-run (incomplete)"
  REVIEW_ONCE=1 pass claude ':' main
  shows 1 1 "REVIEW not-run (empty)"
}

@test "a scope review that succeeds at its second attempt is completed" {
  echo 'Add a --dry-run flag' >"${BATS_TEST_TMPDIR}/request"

  pass claude '[ "$(wc -l <"${SEEN}/calls")" -eq 2 ] || exit 1; echo "a finding"' main "${BATS_TEST_TMPDIR}/request"

  shows 0 2 "REVIEW completed head=${head}"
  grep -qx 'a finding' <<<"${output}"
  grep -qx 'Add a --dry-run flag' "${SEEN}/args"
}

@test "a review that changed the worktree stops with its state shown and is not run again" {
  pass claude 'touch left-behind; exit 1' main

  shows 1 1 "REVIEW stop (the reviewer changed the worktree or moved HEAD)"
  grep -qxF '?? left-behind' <<<"${output}"
  grep -qx "$(git -C "${repo}" rev-parse --short HEAD) fix" <<<"${output}"
}

@test "the scope review fetches the base for both reviews, and a pass after a fix starts at the reviewed commit while that is an ancestor" {
  echo 'Add a --dry-run flag' >"${BATS_TEST_TMPDIR}/request"
  pass claude 'echo ok' main "${BATS_TEST_TMPDIR}/request"
  shows 0 1 "REVIEW completed head=${head}"
  grep -qF " ${merged}..HEAD " "${SEEN}/args"

  # The base moves on origin between the two reviews, which must cover the same range.
  git -C "${repo}" push -q origin "${first}:main"
  git -C "${repo}" update-ref refs/remotes/origin/main "${merged}"
  pass claude 'echo ok' main
  shows 0 1 "REVIEW completed head=${head}"
  grep -qF "/code-review ${merged}..HEAD " "${SEEN}/args"

  pass claude 'echo ok' main "" "${first}"
  shows 0 1 "REVIEW completed head=${head}"
  grep -qF "/code-review ${first}..HEAD " "${SEEN}/args"

  # The reviewed commit is on no branch any more, as after a rebase.
  pass claude 'echo ok' main "" "$(git -C "${repo}" commit-tree -m rebased -p "${first}" 'HEAD^{tree}')"
  shows 0 1 "REVIEW completed head=${head}"
  grep -qF "/code-review ${merged}..HEAD " "${SEEN}/args"
}

@test "a failed fetch stops, and a missing CLI and a range without commits are not-run, all before a reviewer starts" {
  echo 'Add a --dry-run flag' >"${BATS_TEST_TMPDIR}/request"
  pass claude 'echo ok' no-such-branch "${BATS_TEST_TMPDIR}/request"
  shows 1 0 "REVIEW stop (fetching no-such-branch from origin failed)"
  pass no-such-cli 'echo ok' main
  shows 1 0 "REVIEW not-run (no-such-cli is not on PATH)"
  pass claude 'echo ok' main "" "${head}"
  shows 1 0 "REVIEW not-run (No commits after ${head} to review)"
}
