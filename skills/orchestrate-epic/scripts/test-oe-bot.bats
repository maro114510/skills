#!/usr/bin/env bats
# Tests for the Bot identity the agents act as, in oe-bot.sh and the oe start guard.
#
# - The identity lives in one worktree: the clone opts in with git config skills.bot, and
#   bot_identity_apply writes the Bot's user, credential helper, and marker into that worktree only.
# - testdata/bot-bin holds a gh that answers the Bot user lookup, and helpers that print tokens and record each call.
#   A bare origin and a clone keep the worktrees real.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

# Builds the clone once, with a bare origin, a seed clone that pushes to it, and a worktree on feat/issue-5. Each case gets its own copy.
setup_file() {
  local base="${BATS_FILE_TMPDIR}/base"
  mkdir -p "${base}"
  base="$(cd "${base}" && pwd -P)"
  export GIT_CONFIG_GLOBAL="${base}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  git config --global user.name owner
  git config --global user.email owner@example.com
  git config --global init.defaultBranch main
  git config --global init.templateDir ""
  git config --global credential.https://github.com.helper '!owner-helper'
  git init -q --bare "${base}/origin.git"
  git clone -q "${base}/origin.git" "${base}/seed" 2>/dev/null
  git -C "${base}/seed" commit -q --allow-empty -m base
  git -C "${base}/seed" push -q origin main
  git clone -q "${base}/origin.git" "${base}/clone"
  # A real opt-in clone reaches GitHub over HTTPS; the bare origin above is only for the trees.
  git -C "${base}/clone" remote set-url origin "https://github.com/maro/x.git"
  git -C "${base}/clone" worktree add -q "${base}/wt" -b feat/issue-5
}

setup() {
  bats_require_minimum_version 1.5.0
  script="${BATS_TEST_DIRNAME}/oe-bot.sh"
  start="${BATS_TEST_DIRNAME}/oe-start.sh"
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  cp -R "${BATS_FILE_TMPDIR}/base/" "${tmp}/"
  # The worktree and its clone, and the seed and its origin, name each other by absolute path.
  echo "gitdir: ${tmp}/clone/.git/worktrees/wt" >"${tmp}/wt/.git"
  echo "${tmp}/wt/.git" >"${tmp}/clone/.git/worktrees/wt/gitdir"
  export GIT_CONFIG_GLOBAL="${tmp}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  # oe start refuses to run without a harness, so its Bot checks run under a fake Claude Code, whatever harness runs the suite.
  unset OE_WORKTREE_ROOT CLAUDE_CODE_SESSION_ID OPENCODE OPENCODE_SESSION_ID DSH_SESSION_ID CODEX_THREAD_ID OE_SESSION_ID
  unset OE_AGENT_LIMIT OE_WATCH_INTERVAL OE_KILL_GRACE OE_END_RETRY_WINDOW OE_END_RETRY_INTERVAL OE_START_WAIT
  export CLAUDECODE=1 FAKE_AGENT_DIR="${tmp}/agent" FAKE_AGENT_MODE=exit:0
  export BOT_CALLS="${tmp}" PATH="${BATS_TEST_DIRNAME}/testdata/bot-bin:${PATH}"
  cd "${tmp}/clone" || return 1
  wt="${tmp}/wt"
  clone="${tmp}/clone"
}

opt_in() {
  git config skills.bot 'maronium[bot]'
}

bot_login_in() {
  (cd "${1}" && source "${script}" && bot_login)
}

apply_in() {
  (cd "${1}" && source "${script}" && bot_identity_apply "${2}")
}

bot_env_in() {
  (cd "${1}" && source "${script}" && bot_env "${2}" && printf '%s\n' "${GH_TOKEN-}")
}

bot_env_start_in() {
  (cd "${1}" && source "${script}" && bot_env_start "${2}" && printf '%s\n' "${GH_TOKEN-}")
}

bot_token_in() {
  (cd "${1}" && source "${script}" && bot_token "${2}")
}

require_in() {
  (cd "${1}" && source "${script}" && bot_require_ready "${2}")
}

bot_git_in() {
  (cd "${1}" && source "${script}" && bot_git "${@:2}")
}

@test "a worktree given the identity acts as the Bot in its commits, its credentials, and its token, while the clone stays the person's" {
  opt_in
  git config --global skills.bot.helper bot-helper
  git config --global http.https://github.com/.extraheader "Authorization: Basic OWNER"
  # An HTTPS push URL may differ from the fetch URL.
  git remote set-url --push origin "https://github.com/maro/x-push.git"

  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 0 ]
  [ "$(git -C "${wt}" config user.name)" = "maronium[bot]" ]
  [ "$(git -C "${wt}" config user.email)" = "123+maronium[bot]@users.noreply.github.com" ]
  [ "$(git -C "${wt}" config --get skills.bot.identity)" = "maronium" ]
  [ "$(git -C "${wt}" config --get credential.https://github.com.useHttpPath)" = "true" ]
  [ "$(git -C "${wt}" config --get-all credential.https://github.com.helper | tail -n3 | tr '\n' ' ')" = " !bot-helper !f() { echo quit=true; }; f " ]
  [ "$(git config user.name)" = "owner" ]
  # The helper cannot replace an inherited http authorization header, so the worktree resets it.
  [ "$(git config --get http.https://github.com/.extraheader)" = "Authorization: Basic OWNER" ]
  [ -z "$(git -C "${wt}" config --get http.https://github.com/.extraheader)" ]

  (cd "${wt}" && echo content >file && git add file && git commit -q -m change)
  [ "$(git -C "${wt}" log -1 --format='%an <%ae>')" = "maronium[bot] <123+maronium[bot]@users.noreply.github.com>" ]

  printf 'protocol=https\nhost=github.com\npath=maro/x.git\n\n' >"${tmp}/request"
  run bash -c 'git -C "$1" credential fill <"$2"' _ "${wt}" "${tmp}/request"
  [ "${status}" -eq 0 ]
  [ "${output}" != "${output#*password=ghs_test_token}" ]
  grep -qx get "${tmp}/helper-calls"
  [ ! -e "${tmp}/owner-calls" ]

  # bot_env puts a fresh token in GH_TOKEN only where the identity is carried, and refuses without a helper.
  run bot_env_in "${wt}" maro/x
  [ "${status}" -eq 0 ]
  [ "${output}" = "ghs_test_token" ]
  grep -qx "token maro/x" "${tmp}/helper-calls"
  run bot_env_in "${clone}" maro/x
  [ "${status}" -eq 0 ]
  [ "${output}" = "" ]
  git config --global --unset skills.bot.helper
  run bot_env_in "${wt}" maro/x
  [ "${status}" -eq 1 ]
  [ "${output}" != "${output#*skills.bot.helper}" ]

  # A clone that opts out clears a reused worktree, which gives the person's settings back.
  git config --unset skills.bot
  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 0 ]
  [ "$(git -C "${wt}" config user.name)" = "owner" ]
  [ -z "$(git -C "${wt}" config --get skills.bot.identity)" ]
  [ "$(git -C "${wt}" config --get credential.https://github.com.helper)" = "!owner-helper" ]
  [ "$(git -C "${wt}" config --get http.https://github.com/.extraheader)" = "Authorization: Basic OWNER" ]
}

@test "bot_env_start and bot_git act as the Bot in a clone that opts in, and as the person in one that does not" {
  git config --global skills.bot.helper bot-helper
  git config --global http.https://github.com/.extraheader "Authorization: Basic OWNER"
  printf 'protocol=https\nhost=github.com\npath=maro/x.git\n\n' >"${tmp}/request"

  run bot_env_start_in "${clone}" maro/x
  [ "${status}" -eq 0 ]
  [ "${output}" = "" ]
  run bash -c 'cd "$1" && source "$2" && bot_git config --get credential.https://github.com.helper' _ "${clone}" "${script}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "!owner-helper" ]

  opt_in
  run bot_env_start_in "${clone}" maro/x
  [ "${status}" -eq 0 ]
  [ "${output}" = "ghs_test_token" ]
  grep -qx "token maro/x" "${tmp}/helper-calls"
  run bash -c 'cd "$1" && source "$2" && bot_git credential fill <"$3"' _ "${clone}" "${script}" "${tmp}/request"
  [ "${status}" -eq 0 ]
  [ "${output}" != "${output#*password=ghs_test_token}" ]
  [ ! -e "${tmp}/owner-calls" ]
  run bash -c 'cd "$1" && source "$2" && bot_git config --get-urlmatch http.extraheader https://github.com/maro/x.git' _ "${clone}" "${script}"
  [ "${status}" -eq 0 ]
  [ -z "${output}" ]

  git config --global --unset skills.bot.helper
  run bot_env_start_in "${clone}" maro/x
  [ "${status}" -eq 1 ]
  [ "${output}" != "${output#*skills.bot.helper}" ]
}

@test "apply refuses a path-scoped http header the host reset cannot clear" {
  opt_in
  git config --global skills.bot.helper bot-helper
  git config --global "http.https://github.com/maro/x.git.extraheader" "Authorization: Basic OWNER"

  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"authorization header"* ]]
  [ -z "$(git -C "${wt}" config --get skills.bot.identity)" ]
}

@test "apply refuses a path-scoped header on any push URL, not only the first" {
  opt_in
  git config --global skills.bot.helper bot-helper
  git remote set-url --add --push origin "https://github.com/maro/first.git"
  git remote set-url --add --push origin "https://github.com/maro/second.git"
  git config --global "http.https://github.com/maro/second.git.extraheader" "Authorization: Basic OWNER"

  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"authorization header"* ]]
  [ -z "$(git -C "${wt}" config --get skills.bot.identity)" ]
}

@test "the worktree stops asking once the Bot helper declines, instead of falling back to the person" {
  opt_in
  git config --global skills.bot.helper failing-helper

  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 0 ]

  printf 'protocol=https\nhost=github.com\npath=maro/x.git\n\n' >"${tmp}/request"
  run bash -c 'GIT_ASKPASS="$1" GIT_TERMINAL_PROMPT=1 git -C "$2" credential fill <"$3"' _ \
    "${BATS_TEST_DIRNAME}/testdata/bot-bin/askpass" "${wt}" "${tmp}/request"
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"told us to quit"* ]]
  [[ "${output}" != *"personname"* ]]
}

@test "bot_identity_apply changes nothing when the clone does not opt in" {
  git config --global skills.bot.helper bot-helper
  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 0 ]
  [ "$(git -C "${wt}" config --get user.name)" = "owner" ]
  [ -z "$(git -C "${wt}" config --get skills.bot.identity)" ]
}

@test "bot_identity_apply refuses when the clone opts in but the helper is unset" {
  opt_in
  git config --global --unset skills.bot.helper || true
  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"skills.bot.helper"* ]]
}

@test "bot_require_ready passes without opt-in, mints when the helper works, and refuses with 1, which a retry can clear, when it fails" {
  run require_in "${clone}" maro/x
  [ "${status}" -eq 0 ]

  opt_in
  git config --global skills.bot.helper bot-helper
  run require_in "${clone}" maro/x
  [ "${status}" -eq 0 ]
  grep -q -- "token maro/x" "${tmp}/helper-calls"

  git config --global skills.bot.helper failing-helper
  HELPER_ERROR="1Password is locked" run require_in "${clone}" maro/x
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"1Password is locked"* ]]
}

@test "bot_git refuses a path-scoped http header it cannot clear" {
  opt_in
  git config --global skills.bot.helper bot-helper
  git config --global "http.https://github.com/maro/x.git.extraheader" "Authorization: Basic OWNER"

  run bash -c 'cd "$1" && source "$2" && bot_git fetch --quiet origin "+refs/heads/main:refs/oe/x"' _ "${clone}" "${script}"
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"authorization header"* ]]
}

@test "apply refuses an SSH remote instead of pushing with the person's key" {
  opt_in
  git config --global skills.bot.helper bot-helper
  git remote set-url origin "ssh://git@github.com:443/maro/x.git"

  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"not an HTTPS GitHub URL"* ]]
  [ -z "$(git -C "${wt}" config --get skills.bot.identity)" ]
}

@test "apply refuses an SSH push URL even when the fetch URL is HTTPS" {
  opt_in
  git config --global skills.bot.helper bot-helper
  git remote set-url --push origin "ssh://git@github.com:443/maro/x.git"

  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"not an HTTPS GitHub URL"* ]]
  [ -z "$(git -C "${wt}" config --get skills.bot.identity)" ]
}

@test "apply refuses a push URL that a pushInsteadOf rule rewrites to SSH" {
  opt_in
  git config --global skills.bot.helper bot-helper
  git config "url.ssh://git@github.com/.pushInsteadOf" "https://github.com/maro/x.git"

  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"not an HTTPS GitHub URL"* ]]
  [ -z "$(git -C "${wt}" config --get skills.bot.identity)" ]
}

@test "apply refuses an SSH fetch URL even when the push URL is HTTPS" {
  opt_in
  git config --global skills.bot.helper bot-helper
  git remote set-url origin "ssh://git@github.com:443/maro/x.git"
  git remote set-url --push origin "https://github.com/maro/x-push.git"

  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"not an HTTPS GitHub URL"* ]]
}

@test "apply refuses a fetch URL that insteadOf rewrites to SSH" {
  opt_in
  git config --global skills.bot.helper bot-helper
  # The push URL stays the HTTPS one, and only the fetch is rewritten to SSH.
  git remote set-url --push origin "https://github.com/maro/other.git"
  git config "url.ssh://git@github.com/.insteadOf" "https://github.com/maro/x.git"

  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"not an HTTPS GitHub URL"* ]]
}

@test "apply refuses a worktree with submodules, whose own settings would keep the person's credentials" {
  opt_in
  git config --global skills.bot.helper bot-helper
  : >"${wt}/.gitmodules"

  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"${wt} has submodules"* ]]
  [ -z "$(git -C "${wt}" config --get skills.bot.identity)" ]
}

@test "a start refuses a clone with submodules with exit 3, which no retry changes, before it creates a worktree" {
  opt_in
  git config --global skills.bot.helper bot-helper
  : >"${clone}/.gitmodules"

  run bash "${start}" owner maro/x 5
  [ "${status}" -eq 3 ]
  [[ "${output}" == *"submodules"* ]]
  [ "$(git worktree list --porcelain | grep -c '^worktree ')" -eq 2 ]
}

@test "a helper named by the clone's own config is ignored" {
  opt_in
  git config skills.bot.helper "sh -c 'echo leaked >${tmp}/leaked'"
  git config --global --unset skills.bot.helper || true

  run bot_token_in "${clone}" maro/x
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"skills.bot.helper"* ]]
  [ ! -e "${tmp}/leaked" ]
}

@test "oe start reads the Bot id before any step and starts nothing when it fails" {
  opt_in
  git config --global skills.bot.helper bot-helper

  GH_BOT_ID=nope run bash "${start}" owner maro/x 5
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"GitHub user id"* ]]
  [ "$(git worktree list --porcelain | grep -c '^worktree ')" -eq 2 ]
}

@test "oe start and oe worktree add exit 3 when the clone opts in but the helper is unset" {
  opt_in
  git config --global --unset skills.bot.helper || true

  run bash "${start}" owner maro/x 5
  [ "${status}" -eq 3 ]
  [[ "${output}" == *"skills.bot.helper"* ]]

  run bash "${BATS_TEST_DIRNAME}/oe" worktree add 5
  [ "${status}" -eq 3 ]
  [[ "${output}" == *"skills.bot.helper"* ]]
  [ "$(git worktree list --porcelain | grep -c '^worktree ')" -eq 2 ]
}

@test "oe start exits 1, which a retry can clear, when one run of the Bot helper fails to mint a token, and starts nothing" {
  opt_in
  git config --global skills.bot.helper failing-helper

  HELPER_ERROR="curl: (6) Could not resolve host: api.github.com" run bash "${start}" owner maro/x 5
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"Could not resolve host"* ]]
  [ "$(git worktree list --porcelain | grep -c '^worktree ')" -eq 2 ]
}

@test "oe start exits 3, which no retry changes, when a path-scoped http header the Bot helper cannot replace is configured, and starts nothing" {
  opt_in
  git config --global skills.bot.helper bot-helper
  git config --global "http.https://github.com/maro/x.git.extraheader" "Authorization: Basic OWNER"

  run bash "${start}" owner maro/x 5
  [ "${status}" -eq 3 ]
  [[ "${output}" == *"authorization header"* ]]
  [ "$(git worktree list --porcelain | grep -c '^worktree ')" -eq 2 ]
}

# Puts feat/issue-6 with a .gitmodules on origin, and lets the opted-in clone fetch it through file://
# while its configured fetch and push URLs stay the HTTPS ones the settings check reads.
issue_6_branch_with_submodules() {
  git -C "${tmp}/seed" remote set-url origin "${tmp}/origin.git"
  git -C "${tmp}/seed" switch -q -c feat/issue-6
  : >"${tmp}/seed/.gitmodules"
  git -C "${tmp}/seed" add .gitmodules
  git -C "${tmp}/seed" commit -q -m submodules
  git -C "${tmp}/seed" push -q origin feat/issue-6
  git config "url.file://${tmp}/origin.git.insteadOf" "https://github.com/maro/x.git"
  git config remote.origin.pushurl "https://github.com/maro/push.git"
}

@test "an Issue branch that brings submodules the shared checkout lacks makes oe worktree add exit 3, which no retry changes, and leaves no worktree" {
  opt_in
  git config --global skills.bot.helper bot-helper
  issue_6_branch_with_submodules

  run bash "${BATS_TEST_DIRNAME}/oe" worktree add 6
  [ "${status}" -eq 3 ]
  [[ "${output}" == *"has submodules"* ]]
  [ ! -e "${tmp}/clone-oe/issue-6" ]

  run bash "${BATS_TEST_DIRNAME}/oe" worktree add 6 --detach
  [ "${status}" -eq 3 ]
  [ ! -e "${tmp}/clone-oe/issue-6" ]
}

@test "an Issue branch that brings submodules the shared checkout lacks makes oe start exit 3 and start nothing" {
  opt_in
  git config --global skills.bot.helper bot-helper
  issue_6_branch_with_submodules

  run bash "${start}" owner maro/x 6
  [ "${status}" -eq 3 ]
  [[ "${output}" == *"has submodules"* ]]
  [ ! -e "${tmp}/clone-oe/issue-6" ]
}

# A value no GitHub login can be: it has a space and a semicolon.
malformed_login='bad login;x'
not_a_login="git config skills.bot is not a GitHub login: ${malformed_login}"

# Asserts that a run read the malformed skills.bot, refused with the one message every reader shares,
# and reached neither GitHub nor the Bot helper before it.
refused_as_not_a_login() {
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"${not_a_login}"* ]]
  [[ "${output}" != *"unexpected gh"* ]]
  [ ! -e "${tmp}/helper-calls" ]
}

@test "bot_login prints the login without the [bot] suffix it carries in REST, and nothing without opt-in" {
  run bot_login_in "${clone}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "" ]

  for value in 'maronium[bot]' maronium; do
    git config skills.bot "${value}"
    run bot_login_in "${clone}"
    echo "${value}: ${output}"
    [ "${status}" -eq 0 ]
    [ "${output}" = "maronium" ]
  done
}

@test "every reader of skills.bot refuses a value that is not a GitHub login, before it reaches GitHub or the Bot helper" {
  opt_in
  git config --global skills.bot.helper bot-helper
  # One worktree carries the identity from when the value was right.
  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 0 ]
  git worktree add -q --detach "${tmp}/fresh"
  rm -f "${tmp}/helper-calls" "${tmp}/gh-calls"
  sha="$(printf 'a%.0s' {1..40})"
  verdict_in() {
    (cd "$1" && bash "${BATS_TEST_DIRNAME}/oe-verdict.sh" maro/x 5 "${sha}" success <<<"Criterion -> met")
  }
  ask_in() {
    (cd "$1" && bash "${BATS_TEST_DIRNAME}/oe-question.sh" maro/x 5 <<<"What should it do?")
  }

  for value in "${malformed_login}" '[bot]'; do
    git config skills.bot "${value}"
    run --separate-stderr bot_login_in "${clone}"
    [ "${status}" -eq 1 ]
    [ "${output}" = "" ]
    [ "${stderr}" = "git config skills.bot is not a GitHub login: ${value}" ]
    run verdict_in "${clone}"
    [ "${status}" -eq 1 ]
    [ "${output}" != "${output#*"git config skills.bot is not a GitHub login: ${value}"}" ]
  done
  [ ! -e "${tmp}/gh-calls" ]
  [ ! -e "${tmp}/helper-calls" ]

  git config skills.bot "${malformed_login}"
  while IFS='|' read -u 4 -r reader; do
    # shellcheck disable=SC2086 # The reader and its arguments are words.
    run ${reader}
    echo "${reader}: ${output}"
    refused_as_not_a_login
    # Git that ran as the person would print the person's name.
    [ "$(grep -cx owner <<<"${output}")" -eq 0 ]
  done 4<<READERS
bot_env_start_in ${clone} maro/x
require_in ${clone} maro/x
apply_in ${clone} ${tmp}/fresh
bot_git_in ${clone} config --get user.name
bash ${start} owner maro/x 5
bash ${BATS_TEST_DIRNAME}/oe-ready.sh maro/x 1
ask_in ${clone}
verdict_in ${clone}
verdict_in ${wt}
READERS
  [ -z "$(git -C "${tmp}/fresh" config --get skills.bot.identity)" ]
  [ "$(git -C "${tmp}/fresh" config --get user.name)" = "owner" ]
  [ "$(git worktree list --porcelain | grep -c '^worktree ')" -eq 3 ]
}

@test "bot_def names the same oe_bot for the value with and without the [bot] suffix" {
  for value in 'example[bot]' example; do
    git config skills.bot "${value}"
    run bash -c 'cd "$1" && source "$2" && bot_def' _ "${clone}" "${script}"
    [ "${status}" -eq 0 ]
    [ "${output}" = 'def oe_bot: "example";' ]
  done
}

@test "oe start, ready, question, and verdict reach their GitHub lookup with both forms of the login" {
  git config --global skills.bot.helper bot-helper
  opt_in
  run apply_in "${clone}" "${wt}"
  [ "${status}" -eq 0 ]
  sha="$(printf 'a%.0s' {1..40})"

  for value in 'maronium[bot]' maronium; do
    git config skills.bot "${value}"

    : >"${tmp}/gh-calls"
    GH_BOT_ID=nope run bash "${start}" owner maro/x 5
    [ "$(cat "${tmp}/gh-calls")" = 'api /users/maronium%5Bbot%5D --jq .id' ]

    run bash "${BATS_TEST_DIRNAME}/oe-ready.sh" maro/x 1
    [[ "${output}" == *'Epic read failed: unexpected gh: api graphql'* ]]

    run bash "${BATS_TEST_DIRNAME}/oe-question.sh" maro/x 5 --answer A
    [[ "${output}" == *'unexpected gh: api repos/maro/x/issues/5/comments?'* ]]

    run bash -c 'cd "$1" && bash "$2" maro/x 5 "$3" success <<<"Criterion -> met"' _ \
      "${wt}" "${BATS_TEST_DIRNAME}/oe-verdict.sh" "${sha}"
    [[ "${output}" == *'unexpected gh: api repos/maro/x/pulls?'* ]]
  done
}
