#!/usr/bin/env bats
# Tests that the create command each skill tells an agent to run takes the PR title as one single-quoted word.
# The title comes from a session that reads a diff, so the shell must expand nothing in it, such as `$(cmd)` or a backtick name.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+, so it ends in `|| false`.

# Puts a hostile title into each `--title` argument of the file's create commands, evaluates it as shell words, and checks it arrives as written.
# The count is how many such arguments the file holds, so one written in a form this check cannot read is noticed.
check_skill() { # <file> <count>
  local word words title q="'\\''"
  words="$(grep -o -E -e "--title ['\"]?<([^>]* )?title>['\"]?" "$1")"
  [ "$(wc -l <<<"${words}" | tr -d ' ')" -eq "$2" ]
  title="fix: \`touch ${BATS_TEST_TMPDIR}/backtick\` \$(touch ${BATS_TEST_TMPDIR}/subst) \$HOME it's"
  while IFS= read -r word; do
    # The quote's replacement sits in q, because bash 3.2 mangles it written inline in the expansion.
    eval "set -- ${word//<*title>/${title//\'/${q}}}"
    [ "$#" -eq 2 ]
    [ "$2" = "${title}" ]
    [ ! -e "${BATS_TEST_TMPDIR}/backtick" ]
    [ ! -e "${BATS_TEST_TMPDIR}/subst" ]
  done <<<"${words}"
}

@test "create-pr Step 6.1 passes the title as one word and expands nothing in it" {
  check_skill "${BATS_TEST_DIRNAME}/../SKILL.md" 1
}

@test "pr-owner step 9 passes the title as one word and expands nothing in it" {
  check_skill "${BATS_TEST_DIRNAME}/../../pr-owner/SKILL.md" 1
}

@test "every create command of create-github-issues passes the title as one word and expands nothing in it" {
  check_skill "${BATS_TEST_DIRNAME}/../../create-github-issues/references/commands.md" 5
}
