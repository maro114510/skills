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
  # The fakes are links to tracked files, because macOS scans each new executable before its first run.
  # fake-parallel.sh records its use, so a run that reaches for GNU parallel is seen.
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-parallel.sh" "${BATS_TEST_TMPDIR}/bin/parallel"
  export PARALLEL_USED="${BATS_TEST_TMPDIR}/parallel-used"
  # fake-bats.sh reports FAKE_BATS_VERSION and otherwise runs the real one, so each test chooses the local version.
  # A running bats puts its libexec copy first on PATH, and that copy fails when called directly, so take the launcher of the running bats.
  # Searching PATH for it finds a version manager's shim first on some hosts, and that shim resolves bats through PATH back to this one.
  export REAL_BATS="${BATS_ROOT}/bin/bats"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-bats.sh" "${BATS_TEST_TMPDIR}/bin/bats"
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

@test "run-bats starts the largest file first" {
  suite "skills/a/scripts/test-a.bats" true
  suite "skills/b/scripts/test-b.bats" true
  suite "tests/top level.bats" "true # the longest file, so it starts before the others"
  BATS_JOBS=1 run bash "${runner}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "ok tests/top level.bats
ok skills/a/scripts/test-a.bats
ok skills/b/scripts/test-b.bats" ]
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

# cases_suite <path> <case name>...: writes a bats file whose case named <case name> appends its own name to $MARKS.
cases_suite() {
  local path="$1" name
  shift
  printf '#!/usr/bin/env bats\n' >"${repo}/${path}"
  for name in "$@"; do
    # shellcheck disable=SC2016 # "${MARKS}" expands in the fixture case, not here.
    printf '@test "%s" {\n  echo "%s" >> "${MARKS}"\n}\n' "${name}" "${name}" >>"${repo}/${path}"
  done
}

@test "run-bats with a shard runs every case across all shards exactly once, naming each file its share holds" {
  marks="${BATS_TEST_TMPDIR}/marks"
  mkdir -p "${marks}"
  cases_suite skills/a/scripts/test-a.bats "a1" "a (b) [c] {d} | e + f*g?" "a3" "a4"
  cases_suite "tests/top level.bats" "t1" "t1 two"
  for shard in 1 2; do
    MARKS="${marks}/${shard}" run bash "${runner}" "${shard}/2"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"ok skills/a/scripts/test-a.bats"* ]] || false
    [[ "${output}" == *"ok tests/top level.bats"* ]] || false
  done
  sort "${marks}/1" "${marks}/2" >"${marks}/all"
  [ "$(wc -l <"${marks}/all" | tr -d ' ')" -eq 6 ]
  [ -z "$(uniq -d "${marks}/all")" ]
  [[ "$(cat "${marks}/all")" == *"a (b) [c] {d} | e + f*g?"* ]] || false
}

@test "the CI workflow runs every shard from 1 to its total, so no case is skipped" {
  workflow="${BATS_TEST_DIRNAME}/../.github/workflows/lint-shell.yml"
  shards="$(sed -n -E 's/^ *shard: \[(.*)\]$/\1/p' "${workflow}" | tr -d ' ' | tr ',' '\n')"
  total="$(sed -n -E 's/^ *total: \[([0-9]+)\]$/\1/p' "${workflow}")"
  [ -n "${total}" ]
  [ "${shards}" = "$(seq 1 "${total}")" ]
}

@test "run-bats with a shard reports a failing indented case with an escaped quote in its title" {
  printf '%s\n' '@test "passing case" { true; }' '  @test "failure with a \"quote\"" { false; }' \
    >"${repo}/tests/top level.bats"
  run bash "${runner}" 1/2
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok tests/top level.bats"* ]] || false
  run bash "${runner}" 2/2
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"not ok 1 failure with"* ]] || false
  [[ "${output}" == *"FAIL tests/top level.bats"* ]] || false
}

@test "run-bats rejects a function-style case before running any shard" {
  suite skills/a/scripts/test-a.bats true
  printf 'failing_case() { # @test\n  false\n}\n' >"${repo}/tests/top.bats"
  run bash "${runner}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"not ok 1 failing_case"* ]] || false
  for shard in 1/2 2/2; do
    run bash "${runner}" "${shard}"
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"unsupported test declaration for sharding in tests/top.bats:1"* ]] || false
    [[ "${output}" != *"ok skills/a/scripts/test-a.bats"* ]] || false
  done
}

@test "run-bats with a shard starts no bats process for a file that holds none of its cases" {
  suite skills/a/scripts/test-a.bats true
  run bash "${runner}" 2/3
  [ "${status}" -eq 0 ]
  [[ "${output}" != *"ok skills/a/scripts/test-a.bats"* ]] || false
  [[ "${output}" != *"FAIL"* ]] || false
  run bash "${runner}" 1/3
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"ok skills/a/scripts/test-a.bats"* ]] || false
}

@test "run-bats rejects a malformed or out-of-range shard before running any suite" {
  marks="${BATS_TEST_TMPDIR}/marks"
  mkdir -p "${marks}"
  suite skills/a/scripts/test-a.bats "echo ran >> ${marks}/ran"
  for bad in 0/2 3/2 1/0 a/2 1/2/3 /2 1/ -1/2 1/-2; do
    run bash "${runner}" "${bad}"
    [ "${status}" -eq 2 ]
    [ ! -e "${marks}/ran" ]
  done
}
