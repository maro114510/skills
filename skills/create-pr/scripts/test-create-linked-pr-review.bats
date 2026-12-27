#!/usr/bin/env bats
# Tests for the review request create-linked-pr.sh makes on a PR the agents' bot opens.
#
# - A fake gh answers each REST call from a JSON file named for its method and path, through the
#   real jq, so the script's own --jq expressions run; a file fail.<name> makes that call fail.
# - A real repository with a GitHub origin keeps git config real; a git wrapper answers only
#   ls-remote, as if HEAD were pushed.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  bats_require_minimum_version 1.5.0
  script="${BATS_TEST_DIRNAME}/create-linked-pr.sh"
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  export GIT_CONFIG_GLOBAL="${tmp}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS GH_TOKEN GITHUB_TOKEN
  : >"${GIT_CONFIG_GLOBAL}"
  real_git="$(command -v git)"
  fixtures="${tmp}/fixtures"
  mkdir -p "${tmp}/bin" "${fixtures}"

  cat >"${tmp}/bin/gh" <<EOF
#!/usr/bin/env bash
printf 'token=%s %s\n' "\${GH_TOKEN:-none}" "\$*" >>"${tmp}/gh-calls"
method=GET path="" expr=. silent=0
if [ "\$1" = pr ] && [ "\$2" = view ]; then
  path=pr-view
  shift 2
fi
[ "\${1:-}" = api ] && shift
while [ \$# -gt 0 ]; do
  case "\$1" in
  -X) method="\$2" && shift ;;
  --jq) expr="\$2" && shift ;;
  -f | -F | --repo | --json) shift ;;
  --silent) silent=1 ;;
  *) [ -n "\${path}" ] || path="\$1" ;;
  esac
  shift
done
name="\$(printf '%s %s' "\${method}" "\${path}" | tr ' /' '__')"
if [ -f "${fixtures}/fail.\${name}" ]; then
  cat "${fixtures}/fail.\${name}" >&2
  exit 1
fi
[ -f "${fixtures}/\${name}.json" ] || {
  echo "unexpected gh: \${name}" >&2
  exit 1
}
[ "\${silent}" = 1 ] || jq -r "\${expr}" "${fixtures}/\${name}.json"
EOF
  cat >"${tmp}/bin/git" <<EOF
#!/usr/bin/env bash
if [ "\$1" = ls-remote ]; then
  printf '%s\t%s\n' "\$("${real_git}" rev-parse HEAD)" "\$3"
  exit 0
fi
exec "${real_git}" "\$@"
EOF
  cat >"${tmp}/bin/bot-helper" <<'EOF'
#!/usr/bin/env bash
[ "$1" = token ] && echo ghs_bot
EOF
  chmod +x "${tmp}/bin/gh" "${tmp}/bin/git" "${tmp}/bin/bot-helper"

  repo="${tmp}/repo"
  git init -q -b feat/issue-12 "${repo}"
  git -C "${repo}" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  git -C "${repo}" remote add origin https://github.com/o/r.git

  echo '{"default_branch":"main","owner":{"login":"o"}}' >"${fixtures}/GET_repos_o_r.json"
  echo '{"node_id":"PR_7","mergeable":true}' >"${fixtures}/GET_repos_o_r_pulls_7.json"
  echo '{"closingIssuesReferences":[{"number":12}]}' >"${fixtures}/GET_pr-view.json"
  echo '{}' >"${fixtures}/POST_repos_o_r_pulls_7_requested_reviewers.json"
  printf 'Summary\n\nCloses #12\n' >"${tmp}/body"
}

# The clone opts in to the bot maronium, and this worktree carries its identity, as oe worktree leaves it.
bot_worktree() {
  git config --global skills.bot.helper "${tmp}/bin/bot-helper"
  git -C "${repo}" config skills.bot maronium
  git -C "${repo}" config skills.bot.identity maronium
}

# GitHub answers that the PR was opened by login $1.
pr_opened_by() {
  printf '{"number":7,"html_url":"https://github.com/o/r/pull/7","user":{"login":"%s"}}\n' "$1" \
    >"${fixtures}/POST_repos_o_r_pulls.json"
}

# Issue 12 has the assignees in JSON array $1 and was written by login $2.
issue_owned_by() {
  printf '{"node_id":"I_12","assignees":%s,"user":{"login":"%s"}}\n' "$1" "$2" \
    >"${fixtures}/GET_repos_o_r_issues_12.json"
}

create() {
  cd "${repo}" || return 1
  run env PATH="${tmp}/bin:${PATH}" LINK_POLL_ATTEMPTS=1 LINK_POLL_INTERVAL=0 bash "${script}" \
    --repo o/r --base main --head feat/issue-12 --draft --title t --body-file "${tmp}/body"
}

# Prints each review request gh received, as "<token> reviewers[]=<login>...", one line per request.
review_requests() {
  grep requested_reviewers "${tmp}/gh-calls" 2>/dev/null |
    sed -E 's/^token=([^ ]*) .*requested_reviewers(.*)/\1\2/; s/ (-f|--silent)//g' || true
}

# Succeeds when the output has a line exactly equal to $1.
has_line() {
  printf '%s\n' "${lines[@]}" | grep -qxF -- "$1"
}

@test "bot opens the PR for an assigned issue: the bot requests the assignee, not the issue author" {
  bot_worktree
  pr_opened_by 'maronium[bot]'
  issue_owned_by '[{"login":"alice"}]' issue-writer
  create
  [ "${status}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  has_line "REVIEW_REQUESTED alice"
  [ "$(review_requests)" = 'ghs_bot reviewers[]=alice' ]
}

@test "bot opens the PR for an unassigned issue: the issue author is requested" {
  bot_worktree
  pr_opened_by 'maronium[bot]'
  issue_owned_by '[]' issue-writer
  create
  [ "${status}" -eq 0 ]
  has_line "REVIEW_REQUESTED issue-writer"
  [ "$(review_requests)" = 'ghs_bot reviewers[]=issue-writer' ]
}

@test "no bot configured: the person's PR requests no review and says nothing about one" {
  pr_opened_by person
  issue_owned_by '[]' issue-writer
  create
  [ "${status}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  [ -z "$(review_requests)" ]
  [[ "${output}" != *REVIEW* && "${output}" != *review* ]]
}

@test "bot configured but the person's own checkout opens the PR: no review is requested" {
  git config --global skills.bot.helper "${tmp}/bin/bot-helper"
  git -C "${repo}" config skills.bot maronium
  pr_opened_by person
  issue_owned_by '[]' issue-writer
  create
  [ "${status}" -eq 0 ]
  [ -z "$(review_requests)" ]
}

@test "the issue author is the PR author, the bot, and nobody is assigned: no request, and a notice says so" {
  bot_worktree
  pr_opened_by 'maronium[bot]'
  issue_owned_by '[]' 'maronium[bot]'
  create
  [ "${status}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  [ -z "$(review_requests)" ]
  has_line "NOTICE: requested no review on https://github.com/o/r/pull/7, because no issue it closes has an owner other than maronium[bot]"
}

@test "assignees include the bot and its plain login: only the other assignee is requested" {
  bot_worktree
  pr_opened_by 'maronium[bot]'
  issue_owned_by '[{"login":"Maronium[bot]"},{"login":"maronium"},{"login":"alice"}]' issue-writer
  create
  [ "${status}" -eq 0 ]
  [ "$(review_requests)" = 'ghs_bot reviewers[]=alice' ]
}

@test "the bot is the issue's only assignee: the issue author is requested instead" {
  bot_worktree
  pr_opened_by 'maronium[bot]'
  issue_owned_by '[{"login":"maronium[bot]"}]' issue-writer
  create
  [ "${status}" -eq 0 ]
  [ "$(review_requests)" = 'ghs_bot reviewers[]=issue-writer' ]
}

@test "a rejected review request still exits 0 with the PR created and linked, and warns" {
  bot_worktree
  pr_opened_by 'maronium[bot]'
  issue_owned_by '[]' issue-writer
  echo "gh: Reviews may only be requested from collaborators. (HTTP 422)" \
    >"${fixtures}/fail.POST_repos_o_r_pulls_7_requested_reviewers"
  create
  [ "${status}" -eq 0 ]
  has_line "https://github.com/o/r/pull/7"
  has_line "LINKED #12"
  has_line "WARN: could not request a review from issue-writer on https://github.com/o/r/pull/7: gh: Reviews may only be requested from collaborators. (HTTP 422)"
}
