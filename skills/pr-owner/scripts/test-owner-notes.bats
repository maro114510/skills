#!/usr/bin/env bats
# Tests for owner-notes.sh.
#
# - Each test writes the GitHub state it needs as JSON, then runs the script against it.
# - orchestrate-epic's testdata/fake-gh.sh stands in for gh, answers every read from that state, and applies every write to it.
# - Issue 5's branch has the open pull request 15.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  bats_require_minimum_version 1.5.0
  notes="${BATS_TEST_DIRNAME}/owner-notes.sh"
  oe_dir="${BATS_TEST_DIRNAME}/../../orchestrate-epic/scripts"
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  printf '#!/usr/bin/env bash\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' "${oe_dir}" >"${BATS_TEST_TMPDIR}/bin/gh"
  chmod +x "${BATS_TEST_TMPDIR}/bin/gh"
  export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
  export OE_GITHUB="${BATS_TEST_TMPDIR}/github.json"
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  cd "${BATS_TEST_TMPDIR}" || return 1
  sent="${BATS_TEST_TMPDIR}/sent"
  expected="${BATS_TEST_TMPDIR}/expected"
}

# Saves a state where Issue 5 has the open pull request 15, whose body is stdin byte for byte.
pr_15_with_body() {
  jq -Rs '{issues: [{number: 5, branch: true, pull_requests: [{number: 15, opened: "07:10", body: .}]}]}' >"${OE_GITHUB}"
}

# Prints the body of pull request 15 byte for byte.
pr_15_body() {
  jq -j '.issues[0].pull_requests[0].body // ""' "${OE_GITHUB}"
}

# Prints how many times the body of pull request 15 was written.
pr_15_writes() {
  jq '.issues[0].pull_requests[0].writes // 0' "${OE_GITHUB}"
}

@test "notes go into a body holding a findings block, a closing reference, and a created-by line, are replaced by later notes, and are gone after empty notes, with the rest unchanged" {
  local body="${BATS_TEST_TMPDIR}/body"
  cat >"${body}" <<'BODY'
## Summary

Adds a retry.

Closes #5

<!-- oe:findings -->
<details>
<summary>Verifier failure on bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb15</summary>

```
criterion 1 -> failed: ran it; observed exit 1
```

</details>
<!-- oe:findings-end -->

<!-- created-by: create-pr -->
BODY
  pr_15_with_body <"${body}"

  run bash "${notes}" o/r 5 <<'NOTES'
Chosen: 3 retries, because no source names a count

- Provisional: the 30 s timeout, until the load test sets one
NOTES

  echo "${output}"
  [ "${status}" -eq 0 ]
  {
    cat "${body}"
    cat <<'BLOCK'


<!-- oe:owner-notes -->
**Owner notes: what no check shows**

- Chosen: 3 retries, because no source names a count
- Provisional: the 30 s timeout, until the load test sets one
<!-- oe:owner-notes-end -->
BLOCK
  } >"${expected}"
  { pr_15_body && echo; } >"${sent}"
  diff "${expected}" "${sent}"

  run bash "${notes}" o/r 5 <<<'Chosen: 5 retries, because the server asks for them'

  [ "${status}" -eq 0 ]
  {
    cat "${body}"
    cat <<'BLOCK'


<!-- oe:owner-notes -->
**Owner notes: what no check shows**

- Chosen: 5 retries, because the server asks for them
<!-- oe:owner-notes-end -->
BLOCK
  } >"${expected}"
  { pr_15_body && echo; } >"${sent}"
  diff "${expected}" "${sent}"

  run bash "${notes}" o/r 5 </dev/null

  [ "${status}" -eq 0 ]
  pr_15_body >"${sent}"
  cmp "${body}" "${sent}"
}

@test "notes replaced in the middle of a body with CRLF line ends keep the text on both sides, and empty notes leave that text alone" {
  printf 'Above\r\n\r\n<!-- oe:owner-notes -->\r\n- old\r\n<!-- oe:owner-notes-end -->\r\n\r\nBelow' | pr_15_with_body

  run bash "${notes}" o/r 5 <<<'Chosen: new'

  [ "${status}" -eq 0 ]
  printf 'Above\r\n\r\n<!-- oe:owner-notes -->\r\n**Owner notes: what no check shows**\r\n\r\n- Chosen: new\r\n<!-- oe:owner-notes-end -->\r\n\r\nBelow' >"${expected}"
  pr_15_body >"${sent}"
  cmp "${expected}" "${sent}"

  run bash "${notes}" o/r 5 </dev/null

  [ "${status}" -eq 0 ]
  printf 'Above\r\n\r\nBelow' >"${expected}"
  pr_15_body >"${sent}"
  cmp "${expected}" "${sent}"
}

@test "notes written into a body whose earlier block lost its end marker lose no text, then or on the next write" {
  printf '<!-- oe:owner-notes -->\n- old\n\nText a person wrote' | pr_15_with_body

  bash "${notes}" o/r 5 <<<'Chosen: first'
  run bash "${notes}" o/r 5 <<<'Chosen: second'

  [ "${status}" -eq 0 ]
  printf '%s\n' '<!-- oe:owner-notes -->' '- old' '' 'Text a person wrote' '' '<!-- oe:owner-notes -->' \
    '**Owner notes: what no check shows**' '' '- Chosen: second' '<!-- oe:owner-notes-end -->' >"${expected}"
  { pr_15_body && echo; } >"${sent}"
  diff "${expected}" "${sent}"
}

@test "a verdict written after the notes keeps them, and notes written after the verdict keep its findings" {
  printf 'Closes #5' | pr_15_with_body
  bash "${notes}" o/r 5 <<<'Chosen: first'
  bash "${oe_dir}/oe" verdict o/r 5 bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb15 failure <<<'criterion 1 -> failed: observed exit 1'
  pr_15_body | grep -Fqx -- '- Chosen: first'

  run bash "${notes}" o/r 5 <<<'Chosen: second'

  [ "${status}" -eq 0 ]
  pr_15_body | grep -Fqx -- '- Chosen: second'
  pr_15_body | grep -Fqx 'criterion 1 -> failed: observed exit 1'
  [ "$(pr_15_body | grep -c '^<!-- oe:')" -eq 4 ]
}

@test "empty notes for a body without a block write nothing" {
  printf 'Closes #5\n' | pr_15_with_body

  run bash "${notes}" o/r 5 </dev/null

  [ "${status}" -eq 0 ]
  [ "$(pr_15_writes)" -eq 0 ]
}

@test "notes for an Issue whose branch has no open pull request exit 1" {
  echo '{"issues": [{"number": 5, "branch": true}]}' >"${OE_GITHUB}"

  run bash "${notes}" o/r 5 <<<'Chosen: x'

  [ "${status}" -eq 1 ]
}

@test "notes whose body read fails exit 1 and write nothing" {
  printf 'Closes #5' | pr_15_with_body

  GH_FAIL=repos/o/r/pulls/15 run bash "${notes}" o/r 5 <<<'Chosen: x'

  [ "${status}" -eq 1 ]
  [ "$(pr_15_writes)" -eq 0 ]
}

@test "notes with an invalid repository or Issue number exit 2" {
  run bash "${notes}" 'o/r/x' 5 <<<'Chosen: x'
  [ "${status}" -eq 2 ]
  run bash "${notes}" o/r 0 <<<'Chosen: x'
  [ "${status}" -eq 2 ]
}

@test "notes from a Bot worktree are written with the Bot token" {
  printf 'Closes #5' | pr_15_with_body
  git init -q
  git config skills.bot 'example[bot]'
  git config extensions.worktreeConfig true
  git config --worktree skills.bot.identity example
  printf '#!/usr/bin/env bash\necho bot-token\n' >"${BATS_TEST_TMPDIR}/bin/bot-helper"
  chmod +x "${BATS_TEST_TMPDIR}/bin/bot-helper"
  git config --global skills.bot.helper bot-helper

  GH_TOKEN=person-token GH_EXPECT_WRITE_TOKEN=bot-token run bash "${notes}" o/r 5 <<<'Chosen: x'

  [ "${status}" -eq 0 ]
  pr_15_body | grep -Fqx -- '- Chosen: x'
}

# Makes another writer append a line to the body of pull request 15 right after each of its first $1 reads.
another_writer_after_reads() {
  cat >"${BATS_TEST_TMPDIR}/bin/gh" <<GH
#!/usr/bin/env bash
bash "${oe_dir}/testdata/fake-gh.sh" "\$@" || exit
[[ "\$*" == "api repos/o/r/pulls/15 --jq"* ]] || exit 0
echo read >>"${BATS_TEST_TMPDIR}/reads"
count="\$(grep -c read "${BATS_TEST_TMPDIR}/reads")"
[[ "\${count}" -le $1 ]] || exit 0
jq --arg line "Other writer \${count}" '.issues[0].pull_requests[0].body += "\n" + \$line' "${OE_GITHUB}" >"${OE_GITHUB}.new"
mv "${OE_GITHUB}.new" "${OE_GITHUB}"
GH
}

@test "notes keep the text another writer added to the body between the read and the write" {
  printf 'Closes #5' | pr_15_with_body
  another_writer_after_reads 1

  run bash "${notes}" o/r 5 <<<'Chosen: x'

  [ "${status}" -eq 0 ]
  printf '%s\n' 'Closes #5' 'Other writer 1' '' '<!-- oe:owner-notes -->' \
    '**Owner notes: what no check shows**' '' '- Chosen: x' '<!-- oe:owner-notes-end -->' >"${expected}"
  { pr_15_body && echo; } >"${sent}"
  diff "${expected}" "${sent}"
}

@test "notes for a body that another writer changes after every read exit 1 and write nothing" {
  printf 'Closes #5' | pr_15_with_body
  another_writer_after_reads 1000

  run bash "${notes}" o/r 5 <<<'Chosen: x'

  [ "${status}" -eq 1 ]
  [ "$(pr_15_writes)" -eq 0 ]
}

@test "an item quoting an Issue reference, a mention, a task item, HTML, or a marker appears in the block in a form that takes no effect" {
  local joiner=$'\xe2\x81\xa0'
  printf 'Body' | pr_15_with_body

  run bash "${notes}" o/r 5 <<'NOTES'
WARN: Closes #7, fixes GH-8, resolves https://github.com/o/r/issues/9
ask @someone
- [ ] merge
<!-- oe:owner-notes-end -->
<!-- hidden
Kept: a < b, C# 7, and @ alone
NOTES

  [ "${status}" -eq 0 ]
  printf '%s\n' 'Body' '' '<!-- oe:owner-notes -->' '**Owner notes: what no check shows**' '' \
    "- WARN: Closes #${joiner}7, fixes GH-${joiner}8, resolves https://github.com/o/r/issues/${joiner}9" \
    "- ask @${joiner}someone" \
    "- [${joiner} ] merge" \
    "- <${joiner}!-- oe:owner-notes-end -->" \
    "- <${joiner}!-- hidden" \
    '- Kept: a < b, C# 7, and @ alone' \
    '<!-- oe:owner-notes-end -->' >"${expected}"
  { pr_15_body && echo; } >"${sent}"
  diff "${expected}" "${sent}"
}
