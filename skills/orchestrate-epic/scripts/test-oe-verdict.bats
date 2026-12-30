#!/usr/bin/env bats
# Tests for oe verdict.
#
# - Each test writes the GitHub state it needs as JSON, then runs oe against it.
# - testdata/fake-gh.sh stands in for gh, answers every read from that state, and applies every write to it.
# - testdata/fake-github.jq lists every field of the state and its default.
# - A pull request's head SHA is named by its number unless head_sha sets it: PR 15's is 38 b's then 15.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

load testdata/version-helpers

setup() {
  bats_require_minimum_version 1.5.0
  # oe ready keeps its cache here, so the cache never outlives a test.
  export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache"
  export OE_STATE_DIR="${BATS_TEST_TMPDIR}/state"
  oe="${BATS_TEST_DIRNAME}/oe"
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  printf '#!/usr/bin/env bash\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' "${BATS_TEST_DIRNAME}" >"${BATS_TEST_TMPDIR}/bin/gh"
  chmod +x "${BATS_TEST_TMPDIR}/bin/gh"
  # Some tests run in a clone, where the version log asks for the install record and the harness version.
  fake_version_commands "${BATS_TEST_TMPDIR}/bin"
  export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
  export OE_GITHUB="${BATS_TEST_TMPDIR}/github.json"
  # 2027-01-15 08:00 UTC
  export OE_NOW=1800000000
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  cd "${BATS_TEST_TMPDIR}" || return 1
  head_of_pr_15=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb15
}

# Saves the GitHub state from stdin.
github() {
  cat >"${OE_GITHUB}"
}

# Saves a state where Issue 5 has its open PR 15 passed its checks.
pr_15_passed_checks() {
  github <<'JSON'
{
  "default_branch": {"checks": {"test": "success"}},
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{"number": 15, "opened": "07:10", "checks": {"test": "success"}}]
  }]
}
JSON
}

# Prints the oe/verify states written on SHA $1, newest first, one per line.
verdicts_on() {
  jq -r --arg sha "$1" '.written_statuses[]? | select(.sha == $sha and .context == "oe/verify") | .state' "${OE_GITHUB}"
}

# Prints the oe/verify statuses written on SHA $1 as JSON, newest first.
statuses_on() {
  jq -c --arg sha "$1" '[.written_statuses[]? | select(.sha == $sha and .context == "oe/verify")]' "${OE_GITHUB}"
}

# Prints the conversation comments on pull request $1 as JSON.
pr_comments() {
  jq -c --argjson n "$1" '[.issues[].pull_requests[]? | select(.number == $n) | .comments // [] | .[]]' "${OE_GITHUB}"
}

# Prints the body of pull request $1.
pr_body() {
  jq -r --argjson n "$1" '.issues[].pull_requests[]? | select(.number == $n) | .body // ""' "${OE_GITHUB}"
}

# Prints the findings block of pull request $1, from its start marker line to its end marker line.
findings_block() {
  pr_body "$1" | sed -n '/^<!-- oe:findings -->$/,/^<!-- oe:findings-end -->$/p'
}

# Prints how many findings blocks the body of pull request $1 holds.
findings_blocks() {
  pr_body "$1" | grep -c '^<!-- oe:findings -->$'
}

# Sets the body of pull request 15 to $1.
pr_15_body() {
  jq --arg body "$1" '.issues[0].pull_requests[0].body = $body' "${OE_GITHUB}" >"${OE_GITHUB}.new"
  mv "${OE_GITHUB}.new" "${OE_GITHUB}"
}

# Prints the action that oe ready gave the Issue numbered $1.
action_of() {
  printf '%s\n' "${lines[@]}" | while IFS=$'\t' read -r n action _; do
    if [ "${n}" = "$1" ]; then
      echo "${action}"
    fi
  done
}

# Prints every file under the state directory with the hash of its content, one per line.
state_files() {
  [ ! -d "${OE_STATE_DIR}" ] || find "${OE_STATE_DIR}" -type f -exec git hash-object {} + | sort
}

@test "a verdict in a clone that opts in without a Bot worktree refuses before writing to GitHub" {
  git init -q
  git config skills.bot 'example[bot]'
  pr_15_passed_checks
  cp "${OE_GITHUB}" "${OE_GITHUB}.before"

  run env GH_TOKEN=person-token GH_EXPECT_WRITE_TOKEN=person-token \
    bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"Criterion -> failed: observed a failure"

  [ "${status}" -eq 1 ]
  [ "${output}" = "oe verdict: git config skills.bot is set, but this worktree has no Bot identity; run from a Bot worktree" ]
  cmp "${OE_GITHUB}.before" "${OE_GITHUB}"
}

# Gives the test's worktree the identity stored by oe start in a clone that opts in.
use_bot_worktree() {
  git init -q
  git config skills.bot 'example[bot]'
  git config extensions.worktreeConfig true
  git config --worktree skills.bot.identity example
}

@test "a verdict in a Bot worktree writes both findings and status with the Bot token" {
  use_bot_worktree
  cat >"${BATS_TEST_TMPDIR}/bin/bot-helper" <<'EOF'
#!/usr/bin/env bash
[ "$#" -eq 2 ] && [ "$1" = token ] && [ "$2" = o/r ] || exit 1
echo bot-token
EOF
  chmod +x "${BATS_TEST_TMPDIR}/bin/bot-helper"
  git config --global skills.bot.helper bot-helper
  pr_15_passed_checks

  run env GH_TOKEN=person-token GH_EXPECT_WRITE_TOKEN=bot-token \
    bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"Criterion -> failed: observed a failure"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = failure ]
  findings_block 15 | grep -Fq 'Criterion -> failed: observed a failure'
}

@test "a verdict in a Bot worktree refuses without writing if the helper is missing, fails, or prints nothing" {
  use_bot_worktree
  pr_15_passed_checks
  cp "${OE_GITHUB}" "${OE_GITHUB}.before"

  run env GH_TOKEN=person-token GH_EXPECT_WRITE_TOKEN=person-token \
    bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"Criterion -> failed: observed a failure"
  [ "${status}" -eq 1 ]
  [ "${lines[0]}" = "git config --global skills.bot.helper is unset, so no Bot token can be minted" ]
  cmp "${OE_GITHUB}.before" "${OE_GITHUB}"

  git config --global skills.bot.helper 'bash bot-helper'
  printf '%s\n' 'echo "test helper failure" >&2' 'exit 1' >bot-helper
  run env GH_TOKEN=person-token GH_EXPECT_WRITE_TOKEN=person-token \
    bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"Criterion -> failed: observed a failure"
  [ "${status}" -eq 1 ]
  [ "${lines[0]}" = "the Bot helper could not print a token for o/r: test helper failure" ]
  cmp "${OE_GITHUB}.before" "${OE_GITHUB}"

  printf '%s\n' 'exit 0' >bot-helper
  run env GH_TOKEN=person-token GH_EXPECT_WRITE_TOKEN=person-token \
    bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"Criterion -> failed: observed a failure"
  [ "${status}" -eq 1 ]
  [ "${lines[0]}" = "the Bot helper printed no token for o/r" ]
  cmp "${OE_GITHUB}.before" "${OE_GITHUB}"
}

@test "a verdict still requires a token when the Bot identity disappears after the first lookup" {
  use_bot_worktree
  pr_15_passed_checks
  cp "${OE_GITHUB}" "${OE_GITHUB}.before"
  export OE_TEST_GIT
  OE_TEST_GIT="$(command -v git)"
  cat >"${BATS_TEST_TMPDIR}/bin/git" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == 'config --get skills.bot.identity' ]]; then
  "${OE_TEST_GIT}" config --worktree --get skills.bot.identity || exit 1
  exec "${OE_TEST_GIT}" config --worktree --unset-all skills.bot.identity
fi
exec "${OE_TEST_GIT}" "$@"
EOF
  chmod +x "${BATS_TEST_TMPDIR}/bin/git"

  run env GH_TOKEN=person-token GH_EXPECT_WRITE_TOKEN=person-token \
    bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"Criterion -> failed: observed a failure"

  [ "${status}" -eq 1 ]
  [ "${lines[0]}" = "git config --global skills.bot.helper is unset, so no Bot token can be minted" ]
  cmp "${OE_GITHUB}.before" "${OE_GITHUB}"
}

@test "a verdict in a clone without skills.bot writes findings and status with the person's token" {
  git init -q
  pr_15_passed_checks

  run env GH_TOKEN=person-token GH_EXPECT_WRITE_TOKEN=person-token \
    bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"Criterion -> failed: observed a failure"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = failure ]
  findings_block 15 | grep -Fq 'Criterion -> failed: observed a failure'
}

@test "a success verdict on the PR head shows up on that SHA with no comment, and a push leaves the new head without a verdict" {
  pr_15_passed_checks
  before="$(state_files)"

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> [behavior] ran it; observed ok"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = success ]
  [ "$(pr_comments 15)" = "[]" ]
  [ "$(state_files)" = "${before}" ]
  run bash "${oe}" ready o/r 1
  [ "$(action_of 5)" = wait-merge ]

  pushed_head=dddddddddddddddddddddddddddddddddddddddd
  jq --arg sha "${pushed_head}" '.issues[0].pull_requests[0].head_sha = $sha' "${OE_GITHUB}" >"${OE_GITHUB}.new"
  mv "${OE_GITHUB}.new" "${OE_GITHUB}"

  run bash "${oe}" ready o/r 1

  [ "$(action_of 5)" = start-verifier ]
  [ -z "$(verdicts_on "${pushed_head}")" ]
  [ "$(verdicts_on "${head_of_pr_15}")" = success ]
}

@test "a failure verdict writes its findings as one block in the PR body with its SHA and state, posts no comment, and oe ready starts an Owner to repair it" {
  pr_15_passed_checks
  pr_15_body "Closes #5"
  before="$(state_files)"

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"criterion 2 -> failed: bats test-timeout.bats; observed exit 0 after 30s"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = failure ]
  [ "$(pr_comments 15)" = "[]" ]
  [ "$(findings_blocks 15)" -eq 1 ]
  block="$(findings_block 15)"
  case "${block}" in
  *"criterion 2 -> failed: bats test-timeout.bats; observed exit 0 after 30s"*) ;;
  *) return 1 ;;
  esac
  case "${block}" in
  *"failure on ${head_of_pr_15}"*) ;;
  *) return 1 ;;
  esac
  case "$(pr_body 15)" in
  "Closes #5"*) ;;
  *) return 1 ;;
  esac
  [ "$(state_files)" = "${before}" ]

  run bash "${oe}" ready o/r 1

  [ "$(action_of 5)" = start-owner ]
  case "${lines[0]}" in
  *"failure verdict"*) ;;
  *) return 1 ;;
  esac
}

@test "a second verdict on the same PR replaces the block, so one block remains and the rest of the body stays" {
  pr_15_passed_checks
  pr_15_body "Closes #5"
  bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"criterion 1 -> failed: ran it; observed exit 1" >/dev/null

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"criterion 2 -> failed: ran it; observed exit 3"

  [ "${status}" -eq 0 ]
  [ "$(findings_blocks 15)" -eq 1 ]
  block="$(findings_block 15)"
  case "${block}" in
  *"criterion 2 -> failed: ran it; observed exit 3"*) ;;
  *) return 1 ;;
  esac
  case "${block}" in
  *"criterion 1"*) return 1 ;;
  *) ;;
  esac
  case "$(pr_body 15)" in
  "Closes #5"*) ;;
  *) return 1 ;;
  esac
}

@test "a success verdict on a 64-digit PR head of a SHA-256 repository shows up on that SHA, as on a 40-digit head" {
  pr_15_passed_checks
  sha256_head="$(printf 'f%.0s' {1..64})"
  jq --arg sha "${sha256_head}" '.issues[0].pull_requests[0].head_sha = $sha' "${OE_GITHUB}" >"${OE_GITHUB}.new"
  mv "${OE_GITHUB}.new" "${OE_GITHUB}"

  run bash "${oe}" verdict o/r 5 "${sha256_head}" success <<<"criterion 1 -> [behavior] ran it; observed ok"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${sha256_head}")" = success ]
  run bash "${oe}" ready o/r 1
  [ "$(action_of 5)" = wait-merge ]
}

@test "a verdict for a SHA that is no longer the PR head writes nothing and exits non-zero" {
  pr_15_passed_checks
  stale_head=eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee

  run --separate-stderr bash "${oe}" verdict o/r 5 "${stale_head}" success <<<"criterion 1 -> [behavior] ok"

  [ "${status}" -eq 4 ]
  [ -z "$(verdicts_on "${stale_head}")" ]
  [ -z "$(verdicts_on "${head_of_pr_15}")" ]
  [ "$(pr_comments 15)" = "[]" ]
}

@test "a verdict for an Issue with no open PR writes nothing and exits non-zero" {
  github <<'JSON'
{
  "issues": [{
    "number": 5,
    "branch": true,
    "pull_requests": [{"number": 15, "state": "closed", "opened": "07:10"}]
  }]
}
JSON

  run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> [behavior] ok"

  [ "${status}" -eq 4 ]
  [ -z "$(verdicts_on "${head_of_pr_15}")" ]
  [ "$(pr_comments 15)" = "[]" ]
}

@test "a verdict with empty findings is refused and writes nothing" {
  pr_15_passed_checks

  run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"   "

  [ "${status}" -eq 2 ]
  [ -z "$(verdicts_on "${head_of_pr_15}")" ]
}

@test "a verdict state other than success or failure is refused and writes nothing" {
  pr_15_passed_checks

  run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" pending <<<"criterion 1 -> none"

  [ "${status}" -eq 2 ]
  [ -z "$(verdicts_on "${head_of_pr_15}")" ]
}

@test "a SHA of 41, 63, or 65 digits, or with uppercase digits, is refused and writes nothing" {
  pr_15_passed_checks
  cp "${OE_GITHUB}" "${OE_GITHUB}.before"
  digits_41="$(printf 'f%.0s' {1..41})"
  digits_63="$(printf 'f%.0s' {1..63})"
  digits_65="$(printf 'f%.0s' {1..65})"
  uppercase_40="$(printf 'F%.0s' {1..40})"
  uppercase_64="$(printf 'F%.0s' {1..64})"

  for sha in "${digits_41}" "${digits_63}" "${digits_65}" "${uppercase_40}" "${uppercase_64}"; do
    run --separate-stderr bash "${oe}" verdict o/r 5 "${sha}" success <<<"criterion 1 -> [behavior] ok"

    [ "${status}" -eq 2 ]
    [ "${stderr_lines[0]}" = "Invalid SHA, expected 40 or 64 hex digits: ${sha}" ]
    cmp "${OE_GITHUB}.before" "${OE_GITHUB}"
  done
}

@test "a failed read of the pull request list writes nothing" {
  pr_15_passed_checks

  GH_FAIL="/pulls?" run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> ok"

  [ "${status}" -eq 1 ]
  case "${stderr}" in
  *"pull request"*) ;;
  *) return 1 ;;
  esac
  [ -z "$(verdicts_on "${head_of_pr_15}")" ]
}

@test "a success verdict that holds an unconfirmed criterion keeps only that line in the block and posts no comment" {
  pr_15_passed_checks
  before="$(state_files)"

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> [behavior] ran it; observed ok
criterion 2 -> unconfirmed: a person must look at the screen"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = success ]
  [ "$(pr_comments 15)" = "[]" ]
  [ "$(findings_blocks 15)" -eq 1 ]
  block="$(findings_block 15)"
  case "${block}" in
  *"success on ${head_of_pr_15}"*"criterion 2 -> unconfirmed: a person must look at the screen"*) ;;
  *) return 1 ;;
  esac
  case "${block}" in
  *"criterion 1"*) return 1 ;;
  *) ;;
  esac
  [ "$(state_files)" = "${before}" ]
}

@test "a success verdict with no unconfirmed criterion removes the block an earlier verdict wrote and keeps the rest of the body" {
  pr_15_passed_checks
  pr_15_body "Closes #5"
  bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"criterion 1 -> failed: ran it; observed exit 1" >/dev/null

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> [behavior] ran it; observed ok"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}" | head -n 1)" = success ]
  [ "$(findings_blocks 15)" -eq 0 ]
  [ "$(pr_body 15)" = "Closes #5" ]
}

@test "a verdict keeps every line of a body whose findings block lost its end marker" {
  local kept state
  kept="Closes #5"$'\n\n'"<!-- oe:findings -->"$'\n'"an old finding"$'\n\n'"Deploy the migration first."$'\n\n'"<!-- oe:owner-notes -->"$'\n'"Watch the queue."
  for state in success failure; do
    pr_15_passed_checks
    pr_15_body "${kept}"

    run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" "${state}" <<<"criterion 1 -> $([ "${state}" = failure ] && echo "failed: ran it; observed exit 1" || echo "[behavior] ran it; observed ok")"

    [ "${status}" -eq 0 ]
    case "$(pr_body 15)" in
    "${kept}"*) ;;
    *) return 1 ;;
    esac
  done
}

@test "a second verdict replaces its own block after a block that lost its end marker, and keeps the text between them" {
  local kept
  kept="Closes #5"$'\n\n'"<!-- oe:findings -->"$'\n'"an old finding"$'\n\n'"Deploy the migration first."
  pr_15_passed_checks
  pr_15_body "${kept}"
  bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"criterion 1 -> failed: ran it; observed exit 1" >/dev/null

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> [behavior] ran it; observed ok"

  [ "${status}" -eq 0 ]
  [ "$(pr_body 15)" = "${kept}" ]
}

@test "a criterion quoting a closing keyword, a mention, a task item, or the end marker appears in the block in a form that takes no effect" {
  pr_15_passed_checks
  end_marker="<!-- oe:findings-end -->"

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<EOF
Closes #1 -> failed: ran it; observed open
@alice approves -> failed: ran it; observed none
- [ ] the box is checked -> failed: ran it; observed unchecked
${end_marker} stays -> failed: ran it; observed gone
\`\`\`\` fence -> failed: ran it; observed broken
EOF

  [ "${status}" -eq 0 ]
  [ "$(findings_blocks 15)" -eq 1 ]
  body="$(pr_body 15)"
  # The end marker the criterion quotes is not one: only the block's own ends the block.
  [ "$(grep -c -- "${end_marker}" <<<"${body}")" -eq 1 ]
  [ "$(tail -n 1 <<<"${body}")" = "${end_marker}" ]
  if grep -Eiq '(close[sd]?|fix(e[sd])?|resolve[sd]?):?[[:space:]]+#[0-9]' <<<"${body}"; then return 1; fi
  if grep -q '@alice' <<<"${body}"; then return 1; fi
  # Every quoted line sits inside one fenced code block, so no line renders as a task item.
  fence="$(grep -E '^`{3,}' <<<"${body}" | head -n 1)"
  [ "${#fence}" -gt 4 ]
  inside="$(awk -v f="${fence}" '$0 == f { n++; next } n == 1' <<<"${body}")"
  [ "$(grep -c -- '-> failed:' <<<"${inside}")" -eq 5 ]
  [ "$(grep -c -- '-> failed:' <<<"${body}")" -eq 5 ]
}

@test "findings beyond the size cap are cut at a line, and the block says how many lines were cut" {
  pr_15_passed_checks
  padding="$(printf '%0300d' 0)"
  long="$(for i in $(seq 1 200); do echo "criterion ${i} -> failed: ran it; observed ${padding}"; done)"

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"${long}"

  [ "${status}" -eq 0 ]
  block="$(findings_block 15)"
  [ "${#block}" -lt 30000 ]
  grep -q '^criterion 1 -> failed' <<<"${block}"
  if grep -q '^criterion 200 -> failed' <<<"${block}"; then return 1; fi
  grep -Eq '[1-9][0-9]* more lines were cut' <<<"${block}"
}

@test "findings whose PR body write failed leave the SHA without a verdict and exit 1" {
  pr_15_passed_checks

  GH_FAIL="PATCH" run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"criterion 1 -> failed: ran it; observed exit 1"

  [ "${status}" -eq 1 ]
  case "${stderr}" in
  *"findings"*) ;;
  *) return 1 ;;
  esac
  [ -z "$(verdicts_on "${head_of_pr_15}")" ]
  [ "$(pr_comments 15)" = "[]" ]
}

@test "a failed read of the PR body leaves the SHA without a verdict and exits 1" {
  pr_15_passed_checks

  GH_FAIL="pulls/15" run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> [behavior] ran it; observed ok"

  [ "${status}" -eq 1 ]
  [ -z "$(verdicts_on "${head_of_pr_15}")" ]
}

# Prints the description of the newest oe/verify status written on SHA $1.
description_on() {
  statuses_on "$1" | jq -r '.[0].description'
}

@test "a success verdict whose findings hold only manual lines is written as success and says nothing was verified" {
  pr_15_passed_checks

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> manual: needs a person to look at the screen"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = success ]
  [ "$(description_on "${head_of_pr_15}")" = "Verifier success on PR #15, but nothing was verified" ]
  run bash "${oe}" ready o/r 1
  [ "$(action_of 5)" = wait-merge ]
}

@test "a success verdict whose findings hold only none lines is written as success and says nothing was verified" {
  pr_15_passed_checks

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> none"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = success ]
  [ "$(description_on "${head_of_pr_15}")" = "Verifier success on PR #15, but nothing was verified" ]
}

@test "a success verdict with one behavior line among none lines keeps the plain description" {
  pr_15_passed_checks

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> none
criterion 2 -> [behavior] ran it; observed ok"

  [ "${status}" -eq 0 ]
  [ "$(description_on "${head_of_pr_15}")" = "Verifier success on PR #15" ]
}

@test "a success verdict with one static line keeps the plain description" {
  pr_15_passed_checks

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> [static] README.md:18"

  [ "${status}" -eq 0 ]
  [ "$(description_on "${head_of_pr_15}")" = "Verifier success on PR #15" ]
}

@test "a success verdict with two unconfirmed lines says in its description that 2 criteria are unconfirmed" {
  pr_15_passed_checks

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> [behavior] ran it; observed ok
criterion 2 -> unconfirmed: tried curl localhost:5432; blocked by connection refused; settles it: a run against the service
criterion 3 -> unconfirmed: tried nothing; blocked by needing macOS; settles it: a run on macOS"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = success ]
  [ "$(description_on "${head_of_pr_15}")" = "Verifier success on PR #15, but 2 criteria are unconfirmed" ]
}

@test "a success verdict with one unconfirmed line says 1 criterion is unconfirmed" {
  pr_15_passed_checks

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> [static] README.md:18
criterion 2 -> unconfirmed: tried nothing; blocked by needing a person; settles it: a person looking at the screen"

  [ "${status}" -eq 0 ]
  [ "$(description_on "${head_of_pr_15}")" = "Verifier success on PR #15, but 1 criterion is unconfirmed" ]
}

@test "a success verdict with only unconfirmed lines says nothing was verified and how many are unconfirmed" {
  pr_15_passed_checks

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> unconfirmed: tried nothing; blocked by needing a deploy; settles it: the deployed page
criterion 2 -> unconfirmed: tried nothing; blocked by needing a device; settles it: a run on the device"

  [ "${status}" -eq 0 ]
  [ "$(description_on "${head_of_pr_15}")" = "Verifier success on PR #15, but nothing was verified and 2 criteria are unconfirmed" ]
}

@test "a success verdict counts unconfirmed lines the size cap cut from the block" {
  pr_15_passed_checks
  padding="$(printf '%0300d' 0)"
  long="$(for i in $(seq 1 200); do echo "criterion ${i} -> unconfirmed: tried nothing; blocked by ${padding}"; done)"

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 0 -> [behavior] ran it; observed ok
${long}"

  [ "${status}" -eq 0 ]
  grep -Eq '[1-9][0-9]* more lines were cut' <<<"$(findings_block 15)"
  [ "$(description_on "${head_of_pr_15}")" = "Verifier success on PR #15, but 200 criteria are unconfirmed" ]
}

@test "a failure verdict keeps the plain description whatever lines its findings hold" {
  pr_15_passed_checks

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"criterion 1 -> none"

  [ "${status}" -eq 0 ]
  [ "$(description_on "${head_of_pr_15}")" = "Verifier failure on PR #15" ]
}

# The start IDs of two Verifiers, and the findings of a success that verified something.
own_start=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
other_start=cccccccccccccccccccccccccccccccc
verified_findings="criterion 1 -> [behavior] ran it; observed ok"

# Gives the test's worktree the start ID $1, as oe worktree records it for a Verifier.
verifier_worktree() {
  git init -q
  printf '%s\n' "$1" >"$(git rev-parse --absolute-git-dir)/oe-start-id"
}

# Saves a state where Issue 5's working marker holds the Verifier start $1 on PR 15's head, with the time of oe's last
# conversion to a draft $2 unless it is empty, and PR 15 is a draft that also has the fields $3, a JSON object.
draft_pr_15() {
  local marker="<!-- oe:working role=verifier at=2027-01-15T07:30:00Z sha=${head_of_pr_15}${2:+ drafted=$2} start=$1 -->"
  jq -n --arg marker "${marker}" --argjson extra "${3:-"{}"}" \
    '{issues: [{number: 5, branch: true, body: $marker,
      pull_requests: [{number: 15, opened: "07:10", draft: true} + $extra]}]}' | github
}

# Prints whether pull request 15 is a draft, and the numbers of the pull requests marked ready for review, on one line.
draft_and_marked() {
  jq -r '"draft=\(.issues[0].pull_requests[0].draft) marked=\((.marked_ready // []) | map(tostring) | join(","))"' "${OE_GITHUB}"
}

@test "a success verdict that verified something marks the draft PR ready when oe made its latest conversion to a draft" {
  verifier_worktree "${own_start}"
  draft_pr_15 "${own_start}" 2027-01-15T07:40:00Z '{"converted_at": "07:40"}'

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"${verified_findings}"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = success ]
  [ "$(draft_and_marked)" = "draft=false marked=15" ]
}

@test "a success verdict that verified something marks a draft PR that no conversion to a draft shows in its timeline" {
  verifier_worktree "${own_start}"
  draft_pr_15 "${own_start}" ""

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"${verified_findings}"

  [ "${status}" -eq 0 ]
  [ "$(draft_and_marked)" = "draft=false marked=15" ]
}

@test "a success verdict leaves a PR that is already ready for review as it is" {
  verifier_worktree "${own_start}"
  draft_pr_15 "${own_start}" "" '{"draft": false}'

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"${verified_findings}"

  [ "${status}" -eq 0 ]
  [ "${output}" = "$(printf 'verdict\tsuccess\t%s' "${head_of_pr_15}")" ]
  [ "$(draft_and_marked)" = "draft=false marked=" ]
}

@test "a failure verdict, a success that verified nothing, and a SHA that is no longer the head mark nothing" {
  verifier_worktree "${own_start}"
  draft_pr_15 "${own_start}" ""

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" failure <<<"criterion 1 -> failed: observed a failure"
  [ "${status}" -eq 0 ]
  [ "$(draft_and_marked)" = "draft=true marked=" ]

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> none"
  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}" | head -n1)" = success ]
  [ "$(draft_and_marked)" = "draft=true marked=" ]

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"criterion 1 -> unconfirmed: could not run it"
  [ "${status}" -eq 0 ]
  [ "$(draft_and_marked)" = "draft=true marked=" ]

  pushed_head=dddddddddddddddddddddddddddddddddddddddd
  jq --arg sha "${pushed_head}" '.issues[0].pull_requests[0].head_sha = $sha' "${OE_GITHUB}" >"${OE_GITHUB}.new"
  mv "${OE_GITHUB}.new" "${OE_GITHUB}"
  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"${verified_findings}"
  [ "${status}" -eq 4 ]
  [ "$(draft_and_marked)" = "draft=true marked=" ]
}

@test "a success verdict leaves the PR a draft when the marker holds another start, or this worktree records none" {
  verifier_worktree "${own_start}"
  draft_pr_15 "${other_start}" ""

  run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"${verified_findings}"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = success ]
  [ "$(draft_and_marked)" = "draft=true marked=" ]
  grep -Fq "not marking PR #15 ready for review" <<<"${stderr}"

  rm -f "$(git rev-parse --absolute-git-dir)/oe-start-id"
  draft_pr_15 "${own_start}" ""

  run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"${verified_findings}"

  [ "${status}" -eq 0 ]
  [ "$(draft_and_marked)" = "draft=true marked=" ]
  grep -Fq "not marking PR #15 ready for review" <<<"${stderr}"
}

@test "a success verdict leaves the PR a draft when the person made its latest conversion to a draft" {
  verifier_worktree "${own_start}"
  # The person converted the PR after oe did, so the latest conversion is not the one the marker holds.
  draft_pr_15 "${own_start}" 2027-01-15T07:40:00Z '{"converted_at": "07:50"}'

  run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"${verified_findings}"

  [ "${status}" -eq 0 ]
  [ "$(draft_and_marked)" = "draft=true marked=" ]
  grep -Fq "not marking PR #15 ready for review" <<<"${stderr}"

  # No marker time means oe converted nothing, so any conversion is the person's.
  draft_pr_15 "${own_start}" "" '{"converted_at": "07:50"}'

  run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"${verified_findings}"

  [ "${status}" -eq 0 ]
  [ "$(draft_and_marked)" = "draft=true marked=" ]
}

@test "a success verdict whose marking fails keeps the verdict and the draft, and exits 0" {
  verifier_worktree "${own_start}"
  draft_pr_15 "${own_start}" ""

  GH_FAIL=markPullRequestReadyForReview run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"${verified_findings}"

  [ "${status}" -eq 0 ]
  [ "${output}" = "$(printf 'verdict\tsuccess\t%s' "${head_of_pr_15}")" ]
  [ "$(verdicts_on "${head_of_pr_15}")" = success ]
  [ "$(draft_and_marked)" = "draft=true marked=" ]
  grep -Fq "marking PR #15 ready for review failed" <<<"${stderr}"
}

@test "a success verdict whose read of the PR's timeline fails keeps the verdict and the draft, and exits 0" {
  verifier_worktree "${own_start}"
  draft_pr_15 "${own_start}" ""

  GH_FAIL=timelineItems run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"${verified_findings}"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = success ]
  [ "$(draft_and_marked)" = "draft=true marked=" ]
  grep -Fq "not marking PR #15 ready for review" <<<"${stderr}"
}

@test "with skills.oe.markReady set to false, a success verdict that verified something leaves the PR a draft" {
  git config --global skills.oe.markReady false
  verifier_worktree "${own_start}"
  draft_pr_15 "${own_start}" ""

  run bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"${verified_findings}"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = success ]
  [ "$(draft_and_marked)" = "draft=true marked=" ]
}

@test "a success verdict leaves the PR a draft when a push moved its head after the verdict's head check" {
  verifier_worktree "${own_start}"
  draft_pr_15 "${own_start}" "" '{"pushed_during_read": true}'

  run --separate-stderr bash "${oe}" verdict o/r 5 "${head_of_pr_15}" success <<<"${verified_findings}"

  [ "${status}" -eq 0 ]
  [ "$(verdicts_on "${head_of_pr_15}")" = success ]
  [ "$(draft_and_marked)" = "draft=true marked=" ]
  grep -Fq "not marking PR #15 ready for review" <<<"${stderr}"
}
