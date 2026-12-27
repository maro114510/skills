#!/usr/bin/env bats
# Tests that each command a skill tells an agent to run delivers a session-written text as written and runs nothing in it.
# The text comes from a session that reads a diff, so it can hold a line that ends a heredoc, such as `EOF`.
# The forms are read from the skill files, and the command each one feeds is a stub that saves its input.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+.

setup() {
  skills="${BATS_TEST_DIRNAME}/../.."
  root="${BATS_TEST_TMPDIR}/skills"
  saved="${BATS_TEST_TMPDIR}/saved"
  marker="${BATS_TEST_TMPDIR}/marker"
  text="${BATS_TEST_TMPDIR}/text"
  mkdir -p "${root}/create-pr/scripts" "${root}/orchestrate-epic/scripts" "${root}/pr-owner/scripts" "${BATS_TEST_TMPDIR}/bin" "${BATS_TEST_TMPDIR}/worktree"

  cat >"${BATS_TEST_TMPDIR}/bin/gh" <<'STUB'
#!/bin/bash
# Saves the text that --body-file, or -i for mmdc, names, or stdin when it names none or `-`.
file=-
while [[ $# -gt 0 ]]; do
  [[ "$1" == --body-file || "$1" == -i ]] && file="$2"
  shift
done
cat -- "${file}" >"${SAVED}"
STUB
  chmod +x "${BATS_TEST_TMPDIR}/bin/gh"
  cp "${BATS_TEST_TMPDIR}/bin/gh" "${BATS_TEST_TMPDIR}/bin/mmdc"
  cp "${BATS_TEST_TMPDIR}/bin/gh" "${root}/create-pr/scripts/create-linked-pr.sh"
  cp "${BATS_TEST_TMPDIR}/bin/gh" "${root}/orchestrate-epic/scripts/oe"
  cp "${BATS_TEST_TMPDIR}/bin/gh" "${root}/pr-owner/scripts/owner-notes.sh"

  cat >"${text}" <<TEXT
fix: keep \`touch ${marker}\` and \$(touch ${marker}) as text

- first line
EOF
touch ${marker}
MERMAID
touch ${marker}
# a line that starts with a hash

Closes #1

Removed-Test: old case -- covered by "new case"
TEXT
}

# Prints the file's bash blocks that match the pattern, each ended by a NUL, without the fence's own indentation.
forms() { # <file> <pattern>
  awk -v pattern="$2" '
    !inside && /^ *```bash$/ { inside = 1; indent = index($0, "`") - 1; block = ""; next }
    inside && /^ *```$/ { inside = 0; if (block ~ pattern) printf "%s%c", block, 0; next }
    inside { block = block substr($0, indent + 1) "\n" }
  ' "$1"
}

# Fills a form's placeholders: the text for a heredoc's lines, its path for a `<... file>` one, and 1 for any other.
# <skill-dir> is the skill that $skill names, create-pr by default.
fill() {
  awk -v text="${text}" -v root="${root}" -v skill="${skill:-create-pr}" -v worktree="${BATS_TEST_TMPDIR}/worktree" '
    heredoc && $0 != heredoc { next }
    heredoc { heredoc = ""; while ((getline line <text) > 0) print line; print; next }
    {
      if (match($0, /<<.?[A-Z]+/)) { heredoc = substr($0, RSTART, RLENGTH); gsub(/[^A-Z]/, "", heredoc) }
      gsub(/<skill-dir>/, root "/" skill)
      gsub(/<skills-root>/, root)
      gsub(/<worktree>/, worktree)
      gsub(/<[^<>]*file>/, text)
      gsub(/<[^<>]*>/, "1")
      print
    }
  '
}

# Runs every form of the file that matches the pattern and checks what the stub saved.
# The count is how many forms the file holds, so one this check cannot read is noticed.
check_forms() { # <file> <pattern> <count>
  local form filled count=0
  while IFS= read -r -d '' form; do
    count=$((count + 1))
    filled="$(fill <<<"${form}")"
    rm -f "${saved}" "${marker}"
    SAVED="${saved}" PATH="${BATS_TEST_TMPDIR}/bin:${PATH}" run bash -c "${filled}"
    echo "form ${count}: exit ${status}: ${output}"
    [ ! -e "${marker}" ]
    cmp "${text}" "${saved}"
  done < <(forms "$1" "$2")
  echo "forms: ${count}"
  [ "${count}" -eq "$3" ]
}

@test "create-pr Step 6.1 delivers a description holding a line EOF as written and runs nothing in it" {
  printf '#!/bin/bash\n' >"${BATS_TEST_TMPDIR}/bin/git" # The form pushes first.
  chmod +x "${BATS_TEST_TMPDIR}/bin/git"
  check_forms "${skills}/create-pr/SKILL.md" 'create-linked-pr[.]sh' 1
}

@test "pr-owner step 9 delivers a PR body holding a line EOF as written and runs nothing in it" {
  check_forms "${skills}/pr-owner/SKILL.md" 'create-linked-pr[.]sh' 1
}

@test "pr-owner step 6 delivers a Question holding a line EOF as written and runs nothing in it" {
  check_forms "${skills}/pr-owner/SKILL.md" 'oe question' 1
}

@test "pr-owner step 10 delivers owner notes holding a line EOF as written and runs nothing in it" {
  skill=pr-owner check_forms "${skills}/pr-owner/SKILL.md" 'owner-notes[.]sh' 1
}

@test "every body command of create-github-issues delivers a body holding a line EOF as written and runs nothing in it" {
  check_forms "${skills}/create-github-issues/references/commands.md" '--body-file' 7
}

@test "commit Step 6 records a message holding a line EOF, a hash line, and trailers as written and runs nothing in it" {
  local form repo="${BATS_TEST_TMPDIR}/repo"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
  git init -q "${repo}"
  git -C "${repo}" config user.name t
  git -C "${repo}" config user.email t@example.com
  git -C "${repo}" config commit.cleanup strip # A person can set this, and it drops lines that start with a hash.
  echo x >"${repo}/file"
  git -C "${repo}" add file
  form="$(forms "${skills}/commit/SKILL.md" 'git commit' | tr '\0' '\n' | fill)"
  run bash -c "cd '${repo}' && ${form}"
  echo "exit ${status}: ${output}"
  [ ! -e "${marker}" ]
  git -C "${repo}" cat-file commit HEAD | sed '1,/^$/d' >"${saved}"
  cmp "${text}" "${saved}"
}

@test "diagram-conventions step 7 delivers a diagram holding a line MERMAID as written and runs nothing in it" {
  check_forms "${skills}/diagram-conventions/SKILL.md" 'mmdc' 1
}
