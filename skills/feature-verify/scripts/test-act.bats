#!/usr/bin/env bats
# Tests for act.sh, run as a whole against a local repository, with testdata/fake-gh.sh as a gh that remembers what was written.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

bats_require_minimum_version 1.5.0

# Verification Issue 9 is blocked by the merged implementation Issue 3 and the merged repair 5. The account has opened the repair of
# another Verification Issue, and an Issue that has a repair's title without its marker.
setup_file() {
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_PREFIX
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
  export files="${BATS_FILE_TMPDIR}"
  mkdir -p "${files}/bin" "${files}/sandbox"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-gh.sh" "${files}/bin/gh"

  git init -q --template= -b main "${files}/sandbox/repo"
  cd "${files}/sandbox/repo" || return 1
  git remote add origin https://github.com/o/r.git
  echo first >product
  git add product
  git commit -q -m first
  echo second >product
  git commit -q -a -m second

  jq -nc "$(<"${BATS_TEST_DIRNAME}/testdata/states.jq")"' response({blockers: [blocker(3; "COMPLETED"), repair(5; "COMPLETED")]})' \
    >"${files}/sandbox/issue.json"
  jq -nc '[
    {url: "https://github.com/o/r/issues/7", title: "Restore the expected behavior listed in #90", body: "<!-- feature-verify:repair -->"},
    {url: "https://github.com/o/r/issues/6", title: "Restore the expected behavior listed in #9", body: "written by hand"}
  ]' >"${files}/sandbox/mine.json"
  printf 'What the runs saw\n' >"${files}/sandbox/body"
}

setup() {
  cp -R "${files}/sandbox/." "${BATS_TEST_TMPDIR}/"
  cd "${BATS_TEST_TMPDIR}/repo" || return 1
  issue=https://github.com/o/r/issues/9
  export FAKE_GH="${BATS_TEST_TMPDIR}" PATH="${files}/bin:${PATH}"
}

act() { run --separate-stderr bash "${BATS_TEST_DIRNAME}/act.sh" "$@"; }

# in_github <file> <filter>: prints what the filter reads from the fake's file.
in_github() { jq -r "$2" "${FAKE_GH}/$1"; }

# blockers: prints the URLs that block Issue 9, beyond the two it starts with.
blockers() { in_github issue.json '.data.repository.issue.blockedBy.nodes[2:] | map(.url) | join(" ")'; }

@test "a create that errors after GitHub made the Issue leads to one linked Issue" {
  FAKE_FAIL=create act repair "${issue}" ../body

  [ "${status}:${output}" = "0:https://github.com/o/r/issues/22" ]
  [ "$(in_github mine.json length)" = 3 ]
  [ "$(blockers)" = https://github.com/o/r/issues/22 ]
}

@test "a new Issue that could not be linked is reported, and a later run links it with what it saw, without a second one" {
  FAKE_FAIL="create link" act repair "${issue}" ../body
  [ "${status}:${output}" = 1: ]
  [[ "${stderr}" == *"https://github.com/o/r/issues/22 does not block ${issue}"* ]] || false

  echo "What the later run saw" >../body
  act repair "${issue}" ../body

  [ "${status}:${output}" = "0:https://github.com/o/r/issues/22" ]
  [ "$(in_github mine.json length)" = 3 ]
  [ "$(in_github mine.json ".[0].body")" = $'What the later run saw\n\n<!-- feature-verify:repair -->' ]
  [ "$(blockers)" = https://github.com/o/r/issues/22 ]
}

@test "nothing is created while the account's open Issues cannot be read" {
  FAKE_FAIL=list act repair "${issue}" ../body

  [ "${status}:${output}" = 1: ]
  [ "$(in_github mine.json length)" = 2 ]
}

@test "next-step.sh counts a filed repair once it is merged" {
  act repair "${issue}" ../body
  [ "${status}" -eq 0 ]
  jq -c '.data.repository.issue.blockedBy.nodes[2] += {state: "CLOSED", stateReason: "COMPLETED"}' ../issue.json >../merged.json
  mv ../merged.json ../issue.json

  run bash "${BATS_TEST_DIRNAME}/next-step.sh" 9 holds,missing holds,missing

  # Two merged repairs make it ask, where the one it started with would make it repair.
  [ "$(jq -r '"\(.step) \(.repairs | join(" "))"' <<<"${output}")" = "ask https://github.com/o/r/issues/5 https://github.com/o/r/issues/22" ]
}

@test "a missing guide is filed with its marker, and one already being written is only linked" {
  act guide "${issue}" ../body
  [ "${status}:${output}" = "0:https://github.com/o/r/issues/22" ]
  [ "$(in_github mine.json '.[0] | "\(.title)|\(.body)"')" = $'Write VERIFICATION.md|What the runs saw\n\n<!-- feature-verify:guide -->' ]

  act link "${issue}" https://github.com/o/r/issues/7

  [ "${status}:${output}" = "0:https://github.com/o/r/issues/7" ]
  [ "$(in_github mine.json length)" = 3 ]
  [ "$(blockers)" = "https://github.com/o/r/issues/22 https://github.com/o/r/issues/7" ]
}

@test "the Issue is closed only after the evidence comment was written, and a question leaves it open" {
  local state='.data.repository.issue.state'

  FAKE_FAIL=comment act close "${issue}" ../body
  [ "${status}:$(in_github issue.json "${state}")" = 1:OPEN ]

  act ask "${issue}" ../body
  [ "${status}:$(in_github issue.json "${state}"):$(<../comments)" = "0:OPEN:What the runs saw" ]

  act close "${issue}" ../body
  [ "${status}:$(in_github issue.json "${state}"):$(grep -c saw ../comments)" = 0:CLOSED:2 ]
  [ "${output}" = https://github.com/o/r/issues/9#issuecomment-1 ]
}

@test "a verifier's worktree holds the commit outside the clone, and goes away with what the verifier left in it" {
  local worktree
  act worktree "$(git rev-parse main~1)"
  [ "${status}" -eq 0 ]
  worktree="${output}"
  [ "$(<"${worktree}/product")" = first ]
  [ "$(git -C "${worktree}" branch --show-current)" = "" ]
  [[ "$(cd "${worktree}" && pwd -P)" != "$(pwd -P)"* ]] || false
  echo edited >"${worktree}/product"
  echo built >"${worktree}/binary"

  act remove-worktree "${worktree}"

  [ "${status}" -eq 0 ]
  [ ! -e "${worktree}" ]
  [ "$(git worktree list | wc -l | tr -d ' ')" = 1 ]
}

@test "an unknown command, an Issue that is no number or URL, and a missing body are refused" {
  for arguments in "" "reopen 9 ../body" "close 9" "close nine ../body" "repair 9 ../none"; do
    # shellcheck disable=SC2086 # each word is an argument.
    act ${arguments}
    [ "${status}:${output}" = 2: ] || {
      printf '%s: exit %s: %s\n' "${arguments}" "${status}" "${output}"
      return 1
    }
  done
  [ ! -e ../comments ]
}
