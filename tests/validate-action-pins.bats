#!/usr/bin/env bats
# Tests for validate-action-pins.sh.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  workflows="${BATS_TEST_TMPDIR}/workflows"
  mkdir -p "${workflows}"
  sha=0123456789abcdef0123456789abcdef01234567
}

check() { # <uses value>
  printf 'jobs:\n  a:\n    steps:\n      - uses: actions/setup@%s # v1\n      - name: Second\n        uses: %s\n' "${sha}" "$1" >"${workflows}/a.yml"
  run bash "${BATS_TEST_DIRNAME}/validate-action-pins.sh" "${workflows}"
}

@test "an action or reusable workflow at a full commit SHA, and a local action, pass" {
  for value in "owner/action@${sha} # v1.2.3" "\"owner/action/sub@${sha}\"" "owner/repo/.github/workflows/w.yml@${sha}" ./local; do
    check "${value}"
    [ "${status}" -eq 0 ]
  done
}

@test "a tag, a branch, a short SHA, and a SHA only in the comment fail and are named with their line" {
  for value in owner/action@v1 owner/repo/.github/workflows/w.yml@main owner/action@0123456 "owner/action@v1 # ${sha}" "'owner/action@v1'"; do
    check "${value}"
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"a.yml:6:"* ]] || return 1
  done
}

@test "only the named workflow of the owner's dotfiles may follow a branch" {
  check maro114510/dotfiles/.github/workflows/reusable-issue-size.yml@main
  [ "${status}" -eq 0 ]
  check maro114510/dotfiles/.github/workflows/other.yml@main
  [ "${status}" -eq 1 ]
}

@test "a directory with no workflow fails instead of passing unread" {
  run bash "${BATS_TEST_DIRNAME}/validate-action-pins.sh" "${BATS_TEST_TMPDIR}/missing"
  [ "${status}" -eq 1 ]
}
