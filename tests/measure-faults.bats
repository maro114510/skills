#!/usr/bin/env bats
# Tests for tests/measure-faults.sh on a fixture repository with one script and one suite.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# shellcheck disable=SC2016 # The fixture's files hold the expansions, not this suite.

setup() {
  repo="${BATS_TEST_TMPDIR}/repo"
  mkdir -p "${repo}/tests" "${BATS_TEST_TMPDIR}/bin"
  cp "${BATS_TEST_DIRNAME}/measure-faults.sh" "${repo}/tests/"
  printf '%s\n' '#!/usr/bin/env bash' '[[ "$1" -gt 3 ]] && echo big' '[[ "$1" -lt 0 ]] && echo negative' 'exit 0' >"${repo}/size.sh"
  printf '@test "4 is big" {\n  [ "$(bash "${BATS_TEST_DIRNAME}/../size.sh" 4)" = big ]\n}\n' >"${repo}/tests/size.bats"
  git -C "${repo}" init -q
  git -C "${repo}" add .
  # The fixture's scripts are harmless, so the real sandbox, which only macOS has, is replaced by one that just runs the command.
  printf '#!/usr/bin/env bash\nshift 8\nexec "$@"\n' >"${BATS_TEST_TMPDIR}/bin/sandbox-exec"
  chmod +x "${BATS_TEST_TMPDIR}/bin/sandbox-exec"
  # Bats puts its internal bats first on PATH, which does not start on its own.
  PATH="${BATS_TEST_TMPDIR}/bin:${PATH//${BATS_LIBEXEC}:/}"
}

# faults ROW...: saves the rows as the fault list, with | for each tab.
faults() {
  printf '%s\n' "$@" | tr '|' '\t' >"${repo}/tests/faults.tsv"
}

@test "a fault the suite notices is caught, one it does not is missed, and the script stays as it was" {
  faults 'size.sh|tests/size.bats|2|-gt|-lt' 'size.sh|tests/size.bats|3|-lt|-le'
  before="$(cat "${repo}/size.sh")"

  run bash "${repo}/tests/measure-faults.sh"

  [ "${status}" -eq 0 ]
  [ "${lines[0]}" = $'caught\tsize.sh\t2\t-gt\t-lt' ]
  [ "${lines[1]}" = $'missed\tsize.sh\t3\t-lt\t-le' ]
  [ "${lines[2]}" = "1 of 2 caught" ]
  [ "$(cat "${repo}/size.sh")" = "${before}" ]
}

@test "a suite that fails without any fault stops the run, because it would count every fault as caught" {
  faults 'size.sh|tests/size.bats|2|-gt|-lt'
  printf '@test "broken" {\n  false\n}\n' >"${repo}/tests/size.bats"

  run bash "${repo}/tests/measure-faults.sh"

  [ "${status}" -eq 1 ]
  [ "${output}" = "error: tests/size.bats fails without a fault" ]
}

@test "a fault whose text is no longer on its line stops the run before any suite starts" {
  faults 'size.sh|tests/size.bats|2|-ge|-lt'

  run bash "${repo}/tests/measure-faults.sh"

  [ "${status}" -eq 2 ]
  [ "${output}" = "error: size.sh:2 does not hold: -ge" ]
}

@test "without sandbox-exec it runs nothing" {
  faults 'size.sh|tests/size.bats|2|-gt|-lt'
  mkdir "${BATS_TEST_TMPDIR}/none"

  PATH="${BATS_TEST_TMPDIR}/none" run "${BASH}" "${repo}/tests/measure-faults.sh"

  [ "${status}" -eq 2 ]
  [ "${output}" = "error: sandbox-exec is needed, because a broken script can write or signal anywhere" ]
}

# cancel_while_running: starts the run, stops it once a suite runs, and leaves the suite's process ID in ${suite}.
cancel_while_running() {
  local runner
  bash "${repo}/tests/measure-faults.sh" 3>&- &
  runner=$!
  timeout 60 bash -c 'until [ -s "$1" ]; do sleep 0.1; done' _ "${BATS_TEST_TMPDIR}/suite"
  suite="$(cat "${BATS_TEST_TMPDIR}/suite")"
  kill -TERM "${runner}"
  status=0
  wait "${runner}" || status=$?
}

@test "a cancelled run stops the suites it started without a fault, before it exits" {
  faults 'size.sh|tests/size.bats|2|-gt|-lt'
  printf '@test "slow" {\n  echo "$$" >"%s"\n  exec sleep 60\n}\n' "${BATS_TEST_TMPDIR}/suite" >"${repo}/tests/size.bats"

  cancel_while_running

  [ "${status}" -eq 143 ]
  run kill -0 "${suite}"
  [ "${status}" -ne 0 ]
}

@test "a cancelled run stops the suites it started with a fault, before it exits" {
  faults 'size.sh|tests/size.bats|2|-gt|-lt'
  printf '@test "slow with the fault" {\n  grep -q -- -gt "${BATS_TEST_DIRNAME}/../size.sh" && return\n  echo "$$" >"%s"\n  exec sleep 60\n}\n' "${BATS_TEST_TMPDIR}/suite" >"${repo}/tests/size.bats"

  cancel_while_running

  [ "${status}" -eq 143 ]
  run kill -0 "${suite}"
  [ "${status}" -ne 0 ]
}
