#!/usr/bin/env bats
# Tests that the create command each skill tells an agent to run takes the PR title as one single-quoted word.
# The title comes from a session that reads a diff, so the shell must expand nothing in it, such as `$(cmd)` or a backtick name.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+, so it ends in `|| false`.

# Puts a hostile title into the skill's `--title` word, evaluates it as shell words, and checks it arrives as written.
check_skill() { # <SKILL.md>
  local word title q="'\\''"
  word="$(grep -o -e '--title [^ ]*' "$1" | head -n 1)"
  [[ "${word}" == *"<title>"* ]] || false
  title="fix: \`touch ${BATS_TEST_TMPDIR}/backtick\` \$(touch ${BATS_TEST_TMPDIR}/subst) \$HOME it's"
  # The quote's replacement sits in q, because bash 3.2 mangles it written inline in the expansion.
  eval "set -- ${word//<title>/${title//\'/${q}}}"
  [ "$#" -eq 2 ]
  [ "$2" = "${title}" ]
  [ ! -e "${BATS_TEST_TMPDIR}/backtick" ]
  [ ! -e "${BATS_TEST_TMPDIR}/subst" ]
}

@test "create-pr Step 6.1 passes the title as one word and expands nothing in it" {
  check_skill "${BATS_TEST_DIRNAME}/../SKILL.md"
}

@test "pr-owner step 9 passes the title as one word and expands nothing in it" {
  check_skill "${BATS_TEST_DIRNAME}/../../pr-owner/SKILL.md"
}
