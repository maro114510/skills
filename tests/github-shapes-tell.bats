#!/usr/bin/env bats
# Tests for tests/github-shapes-tell.sh, which opens the Issue about a failed comparison. No case reaches GitHub.
bats_require_minimum_version 1.5.0
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  mkdir "${BATS_TEST_TMPDIR}/bin"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-gh-tell.sh" "${BATS_TEST_TMPDIR}/bin/gh"
  export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}" TELL_CREATED="${BATS_TEST_TMPDIR}/created"
  title="The weekly check of the fake GitHub failed"
}

tell() {
  run --separate-stderr bash "${BATS_TEST_DIRNAME}/github-shapes-tell.sh" o/r https://github.com/o/r/actions/runs/1
}

@test "a failure opens one Issue assigned to the owner that links the run" {
  tell

  [ "${status}" -eq 0 ]
  [ "$(sed -n 3,8p "${TELL_CREATED}")" = "--repo
o/r
--assignee
o
--title
${title}" ]
  [ "$(grep -c '^create$' "${TELL_CREATED}")" -eq 1 ]
  grep -qF "https://github.com/o/r/actions/runs/1" "${TELL_CREATED}"
}

@test "while that Issue is open no second one is opened, and another Issue does not stand in for it" {
  TELL_OPEN="[{\"title\": \"${title}\", \"html_url\": \"https://github.com/o/r/issues/5\"}]" tell
  [ "${status}" -eq 0 ]
  [ ! -e "${TELL_CREATED}" ]
  [ "${output}" = "Already open: https://github.com/o/r/issues/5" ]

  TELL_OPEN="[{\"title\": \"Another\", \"html_url\": \"u\"}]" tell
  [ "${status}" -eq 0 ]
  [ "$(grep -c '^create$' "${TELL_CREATED}")" -eq 1 ]
}

@test "when the open Issues cannot be read it fails and opens none" {
  TELL_FAIL=1 tell

  [ "${status}" -eq 1 ]
  [ ! -e "${TELL_CREATED}" ]
}
