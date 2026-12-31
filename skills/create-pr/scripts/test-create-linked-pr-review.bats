#!/usr/bin/env bats
# Tests for the review request create-linked-pr.sh makes on a PR the agents' bot opens.
#
# - testdata/fake-gh-json.sh answers each REST call from a JSON file, through the real jq, so the script's own --jq
#   expressions run.
# - A real repository with a GitHub origin keeps git config real; testdata/fake-git-pushed.sh answers only ls-remote.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

# Builds what each test copies: the repository and GitHub's answers.
setup_file() {
  export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS GH_TOKEN GITHUB_TOKEN
  REAL_GIT="$(command -v git)"
  export REAL_GIT files="${BATS_FILE_TMPDIR}"
  mkdir -p "${files}/bin" "${files}/case/github"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-gh-json.sh" "${files}/bin/gh"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-git-pushed.sh" "${files}/bin/git"

  git init -q --template= -b feat/issue-12 "${files}/case/repo"
  git -C "${files}/case/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  git -C "${files}/case/repo" remote add origin https://github.com/o/r.git

  cd "${files}/case/github" || return 1
  echo '{"default_branch":"main","owner":{"login":"o"}}' >GET_repos_o_r.json
  echo '{"node_id":"PR_7","mergeable":true}' >GET_repos_o_r_pulls_7.json
  echo '{"closingIssuesReferences":[{"number":12}]}' >GET_pr-view.json
  echo '{}' >POST_repos_o_r_pulls_7_requested_reviewers.json
  printf 'Summary\n\nCloses #12\n' >"${files}/case/body"
}

setup() {
  script="${BATS_TEST_DIRNAME}/create-linked-pr.sh"
  url=https://github.com/o/r/pull/7
  cp -R "${files}/case/." "${BATS_TEST_TMPDIR}/"
  export FAKE_GH="${BATS_TEST_TMPDIR}/github" GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig"
}

# The person's git config names the helper, and the clone opts in to the bot maronium. With identity, the worktree also carries
# the bot's identity, as oe worktree leaves it.
bot() {
  printf '[skills "bot"]\n\thelper = %s/testdata/fake-bot-helper.sh\n' "${BATS_TEST_DIRNAME}" >"${GIT_CONFIG_GLOBAL}"
  printf '[skills]\n\tbot = maronium\n' >>"${BATS_TEST_TMPDIR}/repo/.git/config"
  [ "${1:-}" != identity ] || printf '[skills "bot"]\n\tidentity = maronium\n' >>"${BATS_TEST_TMPDIR}/repo/.git/config"
}

# create <opener> <assignees of issue 12, a JSON array> <author of issue 12>: creates a PR that GitHub says the opener opened.
create() {
  printf '{"number":7,"html_url":"%s","user":{"login":"%s"}}\n' "${url}" "$1" >"${FAKE_GH}/POST_repos_o_r_pulls.json"
  printf '{"node_id":"I_12","assignees":%s,"user":{"login":"%s"}}\n' "$2" "$3" >"${FAKE_GH}/GET_repos_o_r_issues_12.json"
  cd "${BATS_TEST_TMPDIR}/repo" || return 1
  PATH="${files}/bin:${PATH}" LINK_POLL_ATTEMPTS=1 LINK_POLL_INTERVAL=0 run bash "${script}" \
    --repo o/r --base main --head feat/issue-12 --draft --title t --body-file "${BATS_TEST_TMPDIR}/body"
}

# Prints each review request gh received, as "<token> reviewers[]=<login>...", one line per request.
review_requests() {
  sed -nE '/requested_reviewers/{s/^token=([^ ]*) .*requested_reviewers(.*)/\1\2/; s/ (-f|--silent)//g; p;}' "${FAKE_GH}/calls"
}

# Succeeds when the output has a line exactly equal to $1.
has_line() {
  case $'\n'"${output}"$'\n' in *$'\n'"$1"$'\n'*) ;; *) return 1 ;; esac
}

@test "the bot opens the PR: it requests the assignee other than itself, not the issue author" {
  bot identity
  create 'maronium[bot]' '[{"login":"Maronium[bot]"},{"login":"maronium"},{"login":"alice"}]' issue-writer
  [ "${status}" -eq 0 ]
  has_line "${url}"
  has_line "REVIEW_REQUESTED alice"
  [ "$(review_requests)" = 'ghs_bot reviewers[]=alice' ]
}

@test "the bot is the issue's only assignee: the issue author is requested instead" {
  bot identity
  create 'maronium[bot]' '[{"login":"maronium[bot]"}]' issue-writer
  [ "${status}" -eq 0 ]
  has_line "REVIEW_REQUESTED issue-writer"
  [ "$(review_requests)" = 'ghs_bot reviewers[]=issue-writer' ]
}

@test "the issue author is the PR author, the bot, and nobody is assigned: no request, and a notice says so" {
  bot identity
  create 'maronium[bot]' '[]' 'maronium[bot]'
  [ "${status}" -eq 0 ]
  has_line "${url}"
  [ -z "$(review_requests)" ]
  has_line "NOTICE: requested no review on ${url}, because no issue it closes has an owner other than maronium[bot]"
}

@test "nobody is assigned: the issue author is requested, and a rejected request warns and still exits 0 with the PR linked" {
  bot identity
  echo "gh: Reviews may only be requested from collaborators. (HTTP 422)" >"${FAKE_GH}/fail.POST_repos_o_r_pulls_7_requested_reviewers"
  create 'maronium[bot]' '[]' issue-writer
  [ "${status}" -eq 0 ]
  has_line "${url}"
  [ "$(review_requests)" = 'ghs_bot reviewers[]=issue-writer' ]
  has_line "LINKED #12"
  has_line "WARN: could not request a review from issue-writer on ${url}: gh: Reviews may only be requested from collaborators. (HTTP 422)"
}

@test "a person's PR requests no review and says nothing about one, whether or not the clone has a bot" {
  create person '[]' issue-writer
  [ "${status}" -eq 0 ]
  has_line "${url}"
  [ -z "$(review_requests)" ]
  case "${output}" in *REVIEW* | *review*) return 1 ;; esac

  bot
  create person '[]' issue-writer
  [ "${status}" -eq 0 ]
  [ -z "$(review_requests)" ]
}
