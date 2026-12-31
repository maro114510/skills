#!/usr/bin/env bats
# Tests for discussion.sh, run whole in a local clone, with testdata/fake-gh.sh as gh.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

bats_require_minimum_version 1.5.0

setup() {
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset GIT_DIR GIT_WORK_TREE GH_REPO FAKE_GH_FAILS
  export FAKE_GH="${BATS_TEST_TMPDIR}/gh"
  target="${BATS_TEST_DIRNAME}/discussion.sh"
  mkdir "${FAKE_GH}" "${BATS_TEST_TMPDIR}/bin"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-gh.sh" "${BATS_TEST_TMPDIR}/bin/gh"
  PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
  : >"${FAKE_GH}/writes"
  git init -q --template= "${BATS_TEST_TMPDIR}/repo"
  cd "${BATS_TEST_TMPDIR}/repo" || return 1
  git remote add origin https://github.com/maro114510/skills.git
  # A quote, a command substitution, and a second line, which a body passed as shell text would lose.
  # shellcheck disable=SC2016
  printf '%s\n' "it's \"quoted\"" '$(date)' >body.md
}

# exits <status> <argument>...: runs the script and fails, naming the arguments, unless it exits with the status.
exits() {
  local wanted="$1"
  shift
  run --separate-stderr bash "${target}" "$@"
  [ "${status}" -eq "${wanted}" ] || {
    echo "$*: exit ${status}, wanted ${wanted}: ${output} ${stderr}"
    return 1
  }
}

# wrote <line>...: fails unless exactly these writes reached GitHub, in this order.
wrote() {
  if [ $# -eq 0 ]; then : >wanted; else printf '%s\n' "$@" >wanted; fi
  diff wanted "${FAKE_GH}/writes"
}

# Discussion 7 with a second page of comments, and a comment whose replies go on after the cursor R100.
long_discussion() {
  cat >"${FAKE_GH}/discussion.1.json" <<'JSON'
{"data":{"repository":{"discussion":{"id":"D7","title":"t","body":"b","closed":false,"comments":{"pageInfo":{"hasNextPage":true,"endCursor":"C100"},"nodes":[
{"id":"C1","url":"u1","body":"first","author":{"login":"a"},"replies":{"pageInfo":{"hasNextPage":true,"endCursor":"R100"},"nodes":[{"url":"r1","body":"reply 1","author":{"login":"a"}}]}},
{"id":"C2","url":"u2","body":"second","author":null,"replies":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[]}}]}}}}}
JSON
  cat >"${FAKE_GH}/discussion.2.json" <<'JSON'
{"data":{"repository":{"discussion":{"id":"D7","title":"t","body":"b","closed":false,"comments":{"pageInfo":{"hasNextPage":false,"endCursor":"C101"},"nodes":[
{"id":"C3","url":"u3","body":"third","author":{"login":"a"},"replies":{"pageInfo":{"hasNextPage":false,"endCursor":"R1"},"nodes":[{"url":"r4","body":"reply 4","author":{"login":"a"}}]}}]}}}}}
JSON
  echo '{"data":{"node":{"id":"C1","replies":{"pageInfo":{"hasNextPage":true,"endCursor":"R200"},"nodes":[{"url":"r2","body":"reply 2","author":{"login":"a"}}]}}}}' >"${FAKE_GH}/replies.1.json"
  echo '{"data":{"node":{"id":"C1","replies":{"pageInfo":{"hasNextPage":false,"endCursor":"R201"},"nodes":[{"url":"r3","body":"reply 3","author":{"login":"a"}}]}}}}' >"${FAKE_GH}/replies.2.json"
}

@test "a read prints the Discussion with the comments and replies past the first page" {
  long_discussion
  exits 0 read 7
  jq -r '(.data.repository.discussion // empty | "\(.id) \(.title) \(.body) \(.closed)", (.comments.nodes[] | "\(.id) \(.body): \([.replies.nodes[].body] | join(", "))")),
    (.data.node // empty | "\(.id): \([.replies.nodes[].body] | join(", "))")' <<<"${output}" >got
  printf '%s\n' 'D7 t b false' 'C1 first: reply 1' 'C2 second: ' 'D7 t b false' 'C3 third: reply 4' 'C1: reply 2' 'C1: reply 3' | diff - got
}

@test "a read that fails on a later page prints no part of the Discussion" {
  long_discussion
  for read in discussion replies; do
    export FAKE_GH_FAILS="${read}"
    exits 1 read 7
    [ -z "${output}" ] || {
      echo "${read} failed, yet printed: ${output}"
      return 1
    }
  done
}

@test "a search stays in this repository" {
  echo '{"data":"found"}' >"${FAKE_GH}/search.1.json"
  exits 0 search "some words"
  [ "${output}" = '{"data":"found"}' ]
}

@test "each write sends its text from the file unchanged, and a close comments first" {
  body="$(cat body.md)"
  exits 0 post Ideas "A title" body.md
  exits 0 post General "A title" body.md
  exits 0 comment D7 body.md
  exits 0 rewrite D7 body.md
  exits 0 close D7 OUTDATED body.md
  wrote "createDiscussion r=R_kgDOR_3Rlw c=DIC_kwDOR_3Rl84DKbjP t=A title b=${body}" \
    "createDiscussion r=R_kgDOR_3Rlw c=DIC_kwDOR_3Rl84DKbjN t=A title b=${body}" \
    "addDiscussionComment d=D7 b=${body}" \
    "updateDiscussion d=D7 b=${body}" \
    "addDiscussionComment d=D7 b=${body}" \
    "closeDiscussion d=D7 r=OUTDATED"
}

@test "each write in a clone of another repository exits 2, says why, and writes nothing" {
  git remote set-url origin https://github.com/maro114510/other.git
  while read -r arguments; do
    # shellcheck disable=SC2086 # Each word is an argument.
    exits 2 ${arguments}
    [[ "${stderr}" == *"serves only maro114510/skills"* ]] || {
      echo "${arguments}: ${stderr}"
      return 1
    }
  done <<'ARGUMENTS'
post Ideas title body.md
comment D7 body.md
rewrite D7 body.md
close D7 RESOLVED body.md
ARGUMENTS
  wrote
}

@test "a close whose comment fails leaves the Discussion open" {
  export FAKE_GH_FAILS=addDiscussionComment
  exits 1 close D7 RESOLVED body.md
  wrote
}

@test "a close with a reason GitHub does not have writes no comment" {
  exits 2 close D7 DONE body.md
  wrote
}

@test "a repository that cannot be read is not called another repository, and nothing is written" {
  export FAKE_GH_FAILS=repo
  exits 1 comment D7 body.md
  [[ "${stderr}" != *"serves only"* ]] || {
    echo "${stderr}"
    return 1
  }
  wrote
}

@test "a close that fails after its comment prints the command that only closes" {
  export FAKE_GH_FAILS=closeDiscussion
  exits 1 close D7 RESOLVED body.md
  unset FAKE_GH_FAILS
  bash -c "${stderr_lines[${#stderr_lines[@]} - 1]}"
  wrote "addDiscussionComment d=D7 b=$(cat body.md)" "closeDiscussion d=D7 r=RESOLVED"
}
