#!/usr/bin/env bats
# Tests for issue-refs.sh against throwaway Git repositories.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  target="${BATS_TEST_DIRNAME}/issue-refs.sh"
  # The developer's own git config and hooks must not reach the repositories built here.
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
  : >"${GIT_CONFIG_GLOBAL}"
  out=""
  rc=0
}

# Shows the script's output when a test fails, because bats prints nothing of a bare assertion.
teardown() {
  [ -n "${BATS_TEST_COMPLETED:-}" ] || echo "exit=${rc} output=${out}" >&3
}

# Repo with one base commit plus one commit per argument as its message, all written in one git start.
repo() {
  local d="${BATS_TEST_TMPDIR}/repo" m
  git init -q --template= -b main "${d}"
  {
    printf 'commit refs/heads/base\nmark :1\ncommitter t <t@t> 0 +0000\ndata 4\ninit\nreset refs/heads/main\nfrom :1\n\n'
    for m in "$@"; do
      # The length is in bytes, and every message here is ASCII.
      printf 'commit refs/heads/main\ncommitter t <t@t> 0 +0000\ndata %s\n%s\n' "${#m}" "${m}"
    done
  } | git -C "${d}" fast-import --quiet
  echo "${d}"
}

# invoke <base> <messages...>: runs the script in a repo holding those commits, into rc and out.
invoke() {
  local base="$1" d
  shift
  d="$(repo "$@")"
  rc=0
  out="$(cd "${d}" && bash "${target}" "${base}" 2>&1)" || rc=$?
}

@test "single Closes footer" {
  invoke base $'feat: a\n\n- why\n\nCloses #5'
  [ "${rc}" -eq 0 ]
  [ "${out}" = "Closes #5" ]
}

@test "Related then Closes gives Closes" {
  invoke base $'feat: a\n\nRelated #5' $'feat: b\n\nCloses #5'
  [ "${rc}" -eq 0 ]
  [ "${out}" = "Closes #5" ]
}

@test "Closes then Related is a conflict" {
  invoke base $'feat: a\n\nCloses #5' $'fix: b\n\nRelated #5'
  [ "${rc}" -eq 3 ]
  [ "${out}" = "CONFLICT #5" ]
}

@test "keyword variants map to Closes or Related" {
  invoke base $'feat: a\n\nFixes #7\nresolves: #8\nRelated: #9'
  [ "${rc}" -eq 0 ]
  [ "${out}" = $'Closes #7\nCloses #8\nRelated #9' ]
}

@test "issues are sorted by number" {
  invoke base $'feat: a\n\nCloses #12' $'feat: b\n\nRelated #3'
  [ "${rc}" -eq 0 ]
  [ "${out}" = $'Related #3\nCloses #12' ]
}

@test "no footer prints nothing" {
  invoke base $'feat: a\n\nMentions #5 in prose only.'
  [ "${rc}" -eq 0 ]
  [ -z "${out}" ]
}

@test "unknown base exits 2" {
  invoke nope 'feat: a'
  [ "${rc}" -eq 2 ]
  [ "${out}" = "Usage: issue-refs.sh <base>" ]
}
