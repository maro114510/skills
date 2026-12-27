#!/usr/bin/env bats
# Tests for .github/scripts/shell-gate.sh, which decides whether a change needs the shell checks and whether their results allow a merge.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# So each mid-test `[[ ]]` ends in `|| false`, which fails it on every bash.

setup() {
  gate="${BATS_TEST_DIRNAME}/../.github/scripts/shell-gate.sh"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
  git init -q "${BATS_TEST_TMPDIR}/repo"
  cd "${BATS_TEST_TMPDIR}/repo" || return 1
  change skills/a/SKILL.md
  git tag base
}

# change <path>...: commits one new line in each file.
change() {
  local path
  for path in "$@"; do
    mkdir -p "$(dirname "${path}")"
    echo "line ${RANDOM}" >>"${path}"
  done
  git add -A
  git commit -qm change
}

# decide [<base>]: runs the decision on the change since <base>, keeping only what the workflow reads, its stdout.
decide() {
  run bash -c '"$1" decide "$2" HEAD 2>"$3"' _ "${gate}" "${1:-base}" "${BATS_TEST_TMPDIR}/stderr"
}

@test "decide skips the tests when only Markdown under docs changed" {
  change docs/design/a.md docs/b.md
  decide
  [ "${status}" -eq 0 ]
  [ "${output}" = "needed=false" ]
}

@test "decide skips the tests when only top-level Markdown changed" {
  change README.md
  decide
  [ "${status}" -eq 0 ]
  [ "${output}" = "needed=false" ]
}

@test "decide needs the tests when only a SKILL.md changed" {
  change skills/a/SKILL.md
  decide
  [ "${status}" -eq 0 ]
  [ "${output}" = "needed=true" ]
}

@test "decide needs the tests when a documentation change also touches another file" {
  change docs/a.md README.md tests/x.bats
  decide
  [ "${status}" -eq 0 ]
  [ "${output}" = "needed=true" ]
}

@test "decide needs the tests for each path outside the documentation allowlist" {
  # Each looks like documentation or is a file no list names, so only an exact allowlist runs the tests for all of them.
  for path in docs/tool.sh docs.md/run.sh mydocs/a.md skills/docs/a.md formal/a.md .github/CODEOWNERS .github/PULL_REQUEST_TEMPLATE.md Makefile README.md.sh; do
    git checkout -q -B case base
    change "${path}"
    decide
    [ "${status}" -eq 0 ]
    [ "${output}" = "needed=true" ] || {
      echo "${path}: ${output}"
      return 1
    }
  done
}

@test "decide needs the tests when a skill file moves into docs" {
  mkdir docs
  git mv skills/a/SKILL.md docs/a.md
  git commit -qm move
  decide
  [ "${status}" -eq 0 ]
  [ "${output}" = "needed=true" ]
}

@test "decide needs the tests when a file outside docs is deleted" {
  git rm -q skills/a/SKILL.md
  git commit -qm delete
  decide
  [ "${status}" -eq 0 ]
  [ "${output}" = "needed=true" ]
}

@test "decide needs the tests when no file changed" {
  decide
  [ "${status}" -eq 0 ]
  [ "${output}" = "needed=true" ]
}

@test "decide judges a file name with a newline or a command in it as one path and never prints it" {
  change $'docs/a\nneeded=true\n::error::$(touch ran).md'
  decide
  [ "${status}" -eq 0 ]
  [ "${output}" = "needed=false" ]
  change $'x\ndocs/a.md\n::error::`touch ran`'
  decide
  [ "${status}" -eq 0 ]
  [ "${output}" = "needed=true" ]
  [ ! -e ran ]
  [[ "$(cat "${BATS_TEST_TMPDIR}/stderr")" != *"::error::"* ]] || false
}

@test "decide fails without an answer when the diff cannot be read" {
  change docs/a.md
  # A push that creates a branch reports the all-zero commit as its base.
  for unreadable in 0000000000000000000000000000000000000000 no-such-ref; do
    decide "${unreadable}"
    [ "${status}" -eq 1 ]
    [ -z "${output}" ]
  done
}

@test "decide fails without an answer when the base is empty" {
  change docs/a.md
  run bash -c '"$1" decide "" HEAD 2>/dev/null' _ "${gate}"
  [ "${status}" -eq 2 ]
  [ -z "${output}" ]
}
