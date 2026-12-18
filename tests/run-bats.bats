#!/usr/bin/env bats
# Tests for tests/run-bats.sh: the command that runs every bats suite, one bats process per file.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# So each mid-test `[[ ]]` ends in `|| false`, which fails it on every bash.

setup() {
  # A checkout holding only the runner, so each test chooses the suites it discovers.
  repo="${BATS_TEST_TMPDIR}/repo"
  mkdir -p "${repo}/tests" "${repo}/skills/a/scripts" "${repo}/skills/b/scripts"
  cp "${BATS_TEST_DIRNAME}/run-bats.sh" "${repo}/tests/run-bats.sh"
  runner="${repo}/tests/run-bats.sh"
  # A parallel that records its use, so a run that reaches for GNU parallel is seen.
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  printf '#!/bin/sh\necho used >"%s/parallel-used"\nexit 127\n' "${BATS_TEST_TMPDIR}" >"${BATS_TEST_TMPDIR}/bin/parallel"
  chmod +x "${BATS_TEST_TMPDIR}/bin/parallel"
  # A bats that reports FAKE_BATS_VERSION and otherwise runs the real one, so each test chooses the local version.
  # A running bats puts its libexec copy first on PATH, and that copy fails when called directly, so take the launcher of the running bats.
  # Searching PATH for it finds a version manager's shim first on some hosts, and that shim resolves bats through PATH back to this one.
  real_bats="${BATS_ROOT}/bin/bats"
  # shellcheck disable=SC2016 # the shim body expands in the shim, not here.
  printf '#!/bin/sh\n[ "$1" = --version ] && { echo "Bats ${FAKE_BATS_VERSION}"; exit 0; }\nexec "%s" "$@"\n' "${real_bats}" >"${BATS_TEST_TMPDIR}/bin/bats"
  chmod +x "${BATS_TEST_TMPDIR}/bin/bats"
  export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
  # The repository pins 1.2.3, and the local bats reports it unless a test says otherwise.
  echo 1.2.3 >"${repo}/tests/bats-version"
  export FAKE_BATS_VERSION=1.2.3
}

# suite <path> <test body>: writes a one-test bats file at <path> under the fixture checkout.
suite() {
  printf '#!/usr/bin/env bats\n@test "t" {\n  %s\n}\n' "$2" >"${repo}/$1"
}

@test "run-bats exits 0 and names every suite under skills and tests when all pass" {
  suite skills/a/scripts/test-a.bats true
  suite tests/top.bats true
  run bash "${runner}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok skills/a/scripts/test-a.bats"* ]] || false
  [[ "${output}" == *"ok tests/top.bats"* ]] || false
}

@test "run-bats exits non-zero and names the failing file when one suite fails" {
  suite skills/a/scripts/test-a.bats true
  suite skills/b/scripts/test-b.bats false
  run bash "${runner}"
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"FAIL skills/b/scripts/test-b.bats"* ]] || false
  [[ "${output}" != *"FAIL skills/a/scripts/test-a.bats"* ]] || false
}

@test "run-bats runs two files at the same time when BATS_JOBS is 2" {
  marks="${BATS_TEST_TMPDIR}/marks"
  mkdir -p "${marks}"
  # Each suite passes only if the other one starts while it waits.
  suite skills/a/scripts/test-a.bats "touch ${marks}/a; for _ in \$(seq 50); do [ -e ${marks}/b ] && return 0; sleep 0.1; done; return 1"
  suite skills/b/scripts/test-b.bats "touch ${marks}/b; for _ in \$(seq 50); do [ -e ${marks}/a ] && return 0; sleep 0.1; done; return 1"
  BATS_JOBS=2 run bash "${runner}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok skills/a/scripts/test-a.bats"* ]] || false
  [[ "${output}" == *"ok skills/b/scripts/test-b.bats"* ]] || false
}

@test "run-bats never calls GNU parallel" {
  suite skills/a/scripts/test-a.bats true
  suite skills/b/scripts/test-b.bats true
  run bash "${runner}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok skills/b/scripts/test-b.bats"* ]] || false
  [ ! -e "${BATS_TEST_TMPDIR}/parallel-used" ]
}

@test "run-bats prints a warning naming both versions and still exits 0 when the local bats differs from the pinned one" {
  suite tests/top.bats true
  FAKE_BATS_VERSION=1.2.4 run bash "${runner}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"warning"* ]] || false
  [[ "${output}" == *"1.2.4"* ]] || false
  [[ "${output}" == *"1.2.3"* ]] || false
  [[ "${output}" == *"ok tests/top.bats"* ]] || false
}

@test "run-bats prints no warning when the local bats is the pinned version" {
  suite tests/top.bats true
  run bash "${runner}"
  [ "${status}" -eq 0 ]
  [[ "${output}" != *"warning"* ]] || false
}

@test "run-bats still exits non-zero on a failing suite when the local bats differs from the pinned one" {
  suite tests/top.bats false
  FAKE_BATS_VERSION=1.2.4 run bash "${runner}"
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"warning"* ]] || false
  [[ "${output}" == *"FAIL tests/top.bats"* ]] || false
}

@test "run-bats exits 1 and names each stray test-*.sh file under skills and tests" {
  suite skills/a/scripts/test-a.bats true
  printf '#!/usr/bin/env bash\nexit 0\n' >"${repo}/skills/b/scripts/test-b.sh"
  printf '#!/usr/bin/env bash\nexit 0\n' >"${repo}/tests/test-top.sh"
  run bash "${runner}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"FAIL skills/b/scripts/test-b.sh"* ]] || false
  [[ "${output}" == *"FAIL tests/test-top.sh"* ]] || false
  [[ "${output}" != *"FAIL skills/a/scripts/test-a.bats"* ]] || false
}

@test "run-bats ignores a test-*.sh file outside skills and tests" {
  suite skills/a/scripts/test-a.bats true
  printf '#!/usr/bin/env bash\nexit 0\n' >"${repo}/test-root.sh"
  run bash "${runner}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok skills/a/scripts/test-a.bats"* ]] || false
}
