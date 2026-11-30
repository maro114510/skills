#!/usr/bin/env bats
# Tests for oe end, which writes an agent's end into the working marker and then removes its worktree.
#
# - Each test writes the GitHub state it needs as JSON, then runs oe against it.
# - testdata/fake-gh.sh stands in for gh, answers every read from that state, and applies every write to it.
# - A bare origin holds main and feat/issue-5, and the shared checkout is a clone of it, so worktrees are real.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  bats_require_minimum_version 1.5.0
  export OE_STATE_DIR="${BATS_TEST_TMPDIR}/state"
  oe="${BATS_TEST_DIRNAME}/oe"
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  mkdir -p "${tmp}/bin"
  printf '#!/usr/bin/env bash\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' "${BATS_TEST_DIRNAME}" >"${tmp}/bin/gh"
  chmod +x "${tmp}/bin/gh"
  export PATH="${tmp}/bin:${PATH}"
  export OE_GITHUB="${tmp}/github.json"
  # 2027-01-15 08:00 UTC
  export OE_NOW=1800000000
  export GIT_CONFIG_GLOBAL="${tmp}/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  git config --global user.name test
  git config --global user.email test@example.com
  git config --global init.defaultBranch main
  unset OE_WORKTREE_ROOT

  git init -q --bare "${tmp}/origin.git"
  git clone -q "${tmp}/origin.git" "${tmp}/seed" 2>/dev/null
  echo base >"${tmp}/seed/README"
  git -C "${tmp}/seed" add README
  git -C "${tmp}/seed" commit -q -m base
  git -C "${tmp}/seed" push -q origin main
  git -C "${tmp}/seed" switch -q -c feat/issue-5
  echo work >"${tmp}/seed/work"
  git -C "${tmp}/seed" add work
  git -C "${tmp}/seed" commit -q -m work
  git -C "${tmp}/seed" push -q origin feat/issue-5

  git clone -q "${tmp}/origin.git" "${tmp}/shared"
  cd "${tmp}/shared" || return 1
  wt="${tmp}/shared-oe/issue-5"
}

# Saves Issue 5's body, with the Issue branch on origin, as the GitHub state.
issue_body() {
  jq -n --arg body "$1" '{issues: [{number: 5, branch: true, body: $body}]}' >"${OE_GITHUB}"
}

# Prints Issue 5's body in the saved GitHub state, followed by a "." line so a trailing newline shows.
body() {
  jq -r '.issues[0].body' "${OE_GITHUB}"
  echo .
}

@test "oe end writes the end time into the marker of its own start, changes no other line of the body, and removes the worktree and its branch" {
  issue_body $'## Requirements\n\n- Do it.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z session=s1 -->'
  bash "${oe}" worktree add 5 >/dev/null

  run --separate-stderr bash "${oe}" end o/r 5 2027-01-15T07:00:00Z

  [ "${status}" -eq 0 ]
  [ "$(body)" = "## Requirements

- Do it.

<!-- oe:working role=owner at=2027-01-15T07:00:00Z session=s1 ended=2027-01-15T08:00:00Z -->
." ]
  [ ! -e "${wt}" ]
  run git show-ref --verify --quiet refs/heads/feat/issue-5
  [ "${status}" -ne 0 ]
}

@test "oe end writes the end time of a Verifier's marker after its SHA" {
  sha="$(git -C "${tmp}/seed" rev-parse HEAD)"
  issue_body "<!-- oe:working role=verifier at=2027-01-15T07:00:00Z sha=${sha} -->"
  bash "${oe}" worktree add 5 --detach >/dev/null

  run --separate-stderr bash "${oe}" end o/r 5 2027-01-15T07:00:00Z

  [ "${status}" -eq 0 ]
  [ "$(body)" = "<!-- oe:working role=verifier at=2027-01-15T07:00:00Z sha=${sha} ended=2027-01-15T08:00:00Z -->
." ]
  [ ! -e "${wt}" ]
}

@test "oe end leaves the line endings of a body that uses CRLF" {
  issue_body $'Body.\r\n\r\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z -->\r\n'
  bash "${oe}" worktree add 5 >/dev/null

  run --separate-stderr bash "${oe}" end o/r 5 2027-01-15T07:00:00Z

  [ "${status}" -eq 0 ]
  [ "$(jq -r '.issues[0].body | @json' "${OE_GITHUB}")" = '"Body.\r\n\r\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z ended=2027-01-15T08:00:00Z -->\r\n"' ]
}

@test "oe end for a marker with another start time writes nothing and removes no worktree" {
  issue_body $'Body.\n\n<!-- oe:working role=verifier at=2027-01-15T07:30:00Z sha=0123456789abcdef0123456789abcdef01234567 -->'
  bash "${oe}" worktree add 5 >/dev/null
  before="$(body)"

  run --separate-stderr bash "${oe}" end o/r 5 2027-01-15T07:00:00Z

  [ "${status}" -eq 4 ]
  [ "$(body)" = "${before}" ]
  [ -d "${wt}" ]
}

@test "oe end for an Issue with no marker writes nothing and removes no worktree" {
  issue_body $'Body with no marker.'
  bash "${oe}" worktree add 5 >/dev/null
  before="$(body)"

  run --separate-stderr bash "${oe}" end o/r 5 2027-01-15T07:00:00Z

  [ "${status}" -eq 4 ]
  [ "$(body)" = "${before}" ]
  [ -d "${wt}" ]
}

@test "oe end that cannot write leaves the marker as it was, reports the failure, and exits 1" {
  issue_body $'Body.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z -->'
  bash "${oe}" worktree add 5 >/dev/null
  before="$(body)"

  GH_FAIL="-X PATCH" run --separate-stderr bash "${oe}" end o/r 5 2027-01-15T07:00:00Z

  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *"writing the end time on Issue #5 failed"* ]]
  [ "$(body)" = "${before}" ]
  [[ "$(body)" != *ended=* ]]
}

@test "oe end that cannot read the body writes nothing and exits 1" {
  issue_body $'Body.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z -->'
  bash "${oe}" worktree add 5 >/dev/null
  before="$(body)"

  GH_FAIL="repos/o/r/issues/5" run --separate-stderr bash "${oe}" end o/r 5 2027-01-15T07:00:00Z

  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *"reading the body of Issue #5 failed"* ]]
  [ "$(body)" = "${before}" ]
  [ -d "${wt}" ]
}

@test "a second oe end for the same start keeps the first end time and still removes the worktree" {
  issue_body $'Body.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z ended=2027-01-15T07:30:00Z -->'
  bash "${oe}" worktree add 5 >/dev/null

  run --separate-stderr bash "${oe}" end o/r 5 2027-01-15T07:00:00Z

  [ "${status}" -eq 0 ]
  [ "$(body)" = "Body.

<!-- oe:working role=owner at=2027-01-15T07:00:00Z ended=2027-01-15T07:30:00Z -->
." ]
  [ ! -e "${wt}" ]
}

@test "oe end reads and writes no file under the state directory" {
  issue_body $'<!-- oe:working role=owner at=2027-01-15T07:00:00Z -->'
  mkdir -p "${OE_STATE_DIR}"
  chmod 000 "${OE_STATE_DIR}"

  run --separate-stderr bash "${oe}" end o/r 5 2027-01-15T07:00:00Z
  chmod 755 "${OE_STATE_DIR}"

  [ "${status}" -eq 0 ]
  [ -z "$(ls -A "${OE_STATE_DIR}")" ]
}

@test "invalid arguments end nothing" {
  issue_body $'<!-- oe:working role=owner at=2027-01-15T07:00:00Z -->'
  before="$(body)"

  for args in "o/r" "o/r 5" "o/r five 2027-01-15T07:00:00Z" "o/r 5 yesterday" "o/r 5 2027-01-15T07:00:00Z extra" "o r 5 2027-01-15T07:00:00Z"; do
    # shellcheck disable=SC2086 # the words are split on purpose
    run --separate-stderr bash "${oe}" end ${args}
    [ "${status}" -eq 2 ]
  done
  [ "$(body)" = "${before}" ]
}
