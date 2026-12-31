#!/usr/bin/env bats
# Tests for lang.sh in throwaway Git repositories whose only configuration is what each case sets.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# So each mid-test `[[ ]]` ends in `|| false`, which fails it on every bash.

setup() {
  target="${BATS_TEST_DIRNAME}/lang.sh"
  # The user's own skills.lang must not leak into a case, from config files or from git's environment-variable config.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
  out=""
  err=""
  rc=0
}

# Shows the script's results when a test fails, because bats prints nothing of a bare assertion.
teardown() {
  [ -n "${BATS_TEST_COMPLETED:-}" ] || printf 'exit=%s\nstdout: %s\nstderr: %s\n' "${rc}" "${out}" "${err}" >&3
}

# A fresh repository, so local config set by one case never reaches another. git reads one that holds only these.
repo_with() { # [skills.lang value]
  repo="${BATS_TEST_TMPDIR}/repo"
  mkdir -p "${repo}/.git/objects" "${repo}/.git/refs"
  echo 'ref: refs/heads/main' >"${repo}/.git/HEAD"
  printf '[core]\n\trepositoryformatversion = 0\n' >"${repo}/.git/config"
  if [[ $# -gt 0 ]]; then printf '[skills]\n\tlang = "%s"\n' "$1" >>"${repo}/.git/config"; fi
}

# invoke <args...>: runs the script in the repo, into rc, out and err.
invoke() {
  rc=0
  out="$(cd "${repo}" && bash "${target}" "$@" 2>"${BATS_TEST_TMPDIR}/err")" || rc=$?
  err="$(<"${BATS_TEST_TMPDIR}/err")"
}

@test "skills.lang=en and no argument: en from git config" {
  repo_with en
  invoke
  [ "${rc}" -eq 0 ]
  [ "${out}" = "en (git config)" ]
}

@test "argument ja with skills.lang=en: the argument wins" {
  repo_with en
  invoke ja
  [ "${rc}" -eq 0 ]
  [ "${out}" = "ja (argument)" ]
}

@test "no argument and no skills.lang: ja by default" {
  repo_with
  invoke
  [ "${rc}" -eq 0 ]
  [ "${out}" = "ja (default)" ]
}

@test "skills.lang=fr: exit 2 naming the value and the key, nothing on stdout" {
  repo_with fr
  invoke
  [ "${rc}" -eq 2 ]
  [ -z "${out}" ]
  [ "${err}" = 'Invalid language "fr" from git config skills.lang; use ja or en.' ]
}

@test "argument fr: exit 2 naming the value and the argument" {
  repo_with
  invoke fr
  [ "${rc}" -eq 2 ]
  [ -z "${out}" ]
  [ "${err}" = 'Invalid language "fr" from argument lang; use ja or en.' ]
}

@test "empty skills.lang: exit 2 instead of the default" {
  repo_with ''
  invoke
  [ "${rc}" -eq 2 ]
  [ -z "${out}" ]
  [ "${err}" = 'Invalid language "" from git config skills.lang; use ja or en.' ]
}

@test "empty argument: exit 2 instead of reading git config" {
  repo_with
  invoke ''
  [ "${rc}" -eq 2 ]
  [ -z "${out}" ]
  [ "${err}" = 'Invalid language "" from argument lang; use ja or en.' ]
}

@test "argument en with skills.lang=fr: a broken config cannot block the argument" {
  repo_with fr
  invoke en
  [ "${rc}" -eq 0 ]
  [ "${out}" = "en (argument)" ]
}

@test "two arguments: exit 2 with usage" {
  repo_with
  invoke ja en
  [ "${rc}" -eq 2 ]
  [ -z "${out}" ]
  [ "${err}" = "Usage: lang.sh [<value>]" ]
}

@test "unreadable git config: exit 1 with git's error, not the default" {
  repo_with
  printf '[broken\n' >>"${repo}/.git/config"
  invoke
  [ "${rc}" -eq 1 ]
  [ -z "${out}" ]
  [[ "${err}" == *"config"* ]] || false
}
