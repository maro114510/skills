#!/usr/bin/env bats
# Tests that the create command each skill tells an agent to run takes the PR title as one single-quoted word.
# The title comes from a session that reads a diff, so the shell must expand nothing in it, such as `$(cmd)` or a backtick name.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# So each mid-test `[[ ]]` ends in `|| false`, which fails it on every bash.

setup() {
  skills_root="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  work="${BATS_TEST_TMPDIR}/work"
  mkdir -p "${work}"
  out=""
  rc=0
}

# Shows the evaluated words when a test fails, because bats prints nothing of a bare assertion.
teardown() {
  [ -n "${BATS_TEST_COMPLETED:-}" ] || printf 'exit=%s\noutput: %s\n' "${rc}" "${out}" >&3
}

# The text after `--title ` on each line of a fenced code block in the skill, one per line.
title_commands() { # <SKILL.md>
  awk '
    /^[[:space:]]*```/ { in_block = !in_block; next }
    in_block {
      i = index($0, "--title ")
      if (i > 0) print substr($0, i + length("--title "))
    }
  ' "$1"
}

# Evaluates the `--title` word of the skill's command as the shell would, with <title> replaced by the written form of ${title}.
# Prints the number of words the title came to, then each word of the title's command as one line.
# The command's own line continuation and heredoc are cut, because only the words before them are the command line.
eval_title() { # <SKILL.md>
  local line cmd written
  line="$(title_commands "$1" | head -n 1)"
  [ -n "${line}" ] || { echo "no --title in a command block of $1" >&2; return 1; }
  [[ "${line}" == *"<title>"* ]] || { echo "no <title> in the --title word of $1" >&2; return 1; }
  written="${title//\'/\'\\\'\'}"
  cmd="${line//<title>/${written}}"
  cmd="${cmd%%<<*}"
  cmd="${cmd%\\ }"
  cmd="${cmd%\\}"
  (cd "${work}" && eval "set -- ${cmd}" && printf '%s\n' "$@")
}

# A title holding a backtick name, a command substitution, a variable, and a quote; each would run or expand in double quotes.
make_title() {
  title="fix: \`touch ${work}/backtick\` \$(touch ${work}/subst) \$HOME it's"
}

check_skill() { # <SKILL.md>
  make_title
  rc=0
  out="$(eval_title "$1")" || rc=$?
  [ "${rc}" -eq 0 ]
  # The first word is the title and the next words are the flags that follow it, so the title is exactly one word.
  [ "$(printf '%s\n' "${out}" | head -n 1)" = "${title}" ]
  [ "$(printf '%s\n' "${out}" | sed -n 2p)" = "--body-file" ] || [ "$(printf '%s\n' "${out}" | sed -n 2p)" = "" ]
  [ ! -e "${work}/backtick" ]
  [ ! -e "${work}/subst" ]
}

@test "create-pr Step 6.1 passes the title as one word and expands nothing in it" {
  check_skill "${skills_root}/create-pr/SKILL.md"
}

@test "pr-owner step 9 passes the title as one word and expands nothing in it" {
  check_skill "${skills_root}/pr-owner/SKILL.md"
}

@test "a skill with no title in a command block fails instead of passing" {
  printf '%s\n' 'no command here' >"${work}/empty.md"
  rc=0
  out="$(eval_title "${work}/empty.md" 2>&1)" || rc=$?
  [ "${rc}" -ne 0 ]
}

@test "a title word without the <title> placeholder fails instead of passing" {
  printf '%s\n' '```bash' "x --title 'fixed' \\" '```' >"${work}/fixed.md"
  make_title
  rc=0
  out="$(eval_title "${work}/fixed.md" 2>&1)" || rc=$?
  [ "${rc}" -ne 0 ]
}

@test "a double-quoted title word is caught: it expands the substitution" {
  printf '%s\n' '```bash' "x --title \"<title>\" \\" '```' >"${work}/dq.md"
  make_title
  # The check runs in a subshell, so the marker it leaves is what shows the command ran.
  rc=0
  eval_title "${work}/dq.md" >/dev/null 2>&1 || rc=$?
  [ -e "${work}/subst" ]
}
