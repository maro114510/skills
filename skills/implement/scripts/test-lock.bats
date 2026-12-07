#!/usr/bin/env bats
# Tests for lock.sh, against a throwaway repo whose origin is a local bare repo and a fake gh.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  # The developer's own git config and hooks must not reach the repositories built here.
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
  : >"${GIT_CONFIG_GLOBAL}"
  target="${BATS_TEST_DIRNAME}/lock.sh"
  work="${BATS_TEST_TMPDIR}"
  origin="${work}/origin.git"
  git init -q --bare "${origin}"
  repo="${work}/repo"
  git init -q -b main "${repo}"
  git -C "${repo}" -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  git -C "${repo}" remote add origin "${origin}"
  git -C "${repo}" push -q origin main
  cd "${repo}" || return 1
  # The fake gh answers REST reads from files in ${gh_dir}: pulls.<page>.json holds one page of the branch's closed
  # pull requests, and issue.json the Issue. Every GraphQL-backed command fails on the rate limit, as it does once the
  # GraphQL limit is spent, and is recorded in ${gh_dir}/graphql, which fails the test in teardown.
  gh_dir="${work}/gh"
  mkdir -p "${work}/bin" "${gh_dir}"
  echo '[]' >"${gh_dir}/pulls.1.json"
  echo '{"state":"open"}' >"${gh_dir}/issue.json"
  cat >"${work}/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$1 $2" in
"api graphql" | "pr list" | "issue view")
  echo "$*" >>"${FAKE_GH_DIR}/graphql"
  echo "GraphQL: API rate limit already exceeded for user ID 1." >&2
  exit 1
  ;;
esac
[ "$1" = api ] || exit 2
shift
endpoint="" filter="." paginate=""
while [ $# -gt 0 ]; do
  case "$1" in
  --jq) filter="$2" && shift ;;
  --paginate) paginate=1 ;;
  -*) ;;
  *) endpoint="$1" ;;
  esac
  shift
done
fail() { [ -e "${FAKE_GH_DIR}/fail.$1" ] && echo "HTTP 502: Bad Gateway" >&2 && exit 1; }
case "${endpoint}" in
# Without state=closed the endpoint lists only open pull requests, so a merged one never shows.
"repos/{owner}/{repo}/pulls?"*"head={owner}:feat/issue-7"*"state=closed"* | "repos/{owner}/{repo}/pulls?"*"state=closed"*"head={owner}:feat/issue-7"*)
  fail pulls
  for page in "${FAKE_GH_DIR}"/pulls.*.json; do
    jq -r "${filter}" "${page}" || exit 1
    [ -n "${paginate}" ] || break
  done
  ;;
"repos/{owner}/{repo}/pulls?"*) echo '[]' | jq -r "${filter}" ;;
"repos/{owner}/{repo}/issues/7")
  fail issue
  jq -r "${filter}" "${FAKE_GH_DIR}/issue.json"
  ;;
*) exit 2 ;;
esac
GH
  chmod +x "${work}/bin/gh"
  export FAKE_GH_DIR="${gh_dir}" PATH="${work}/bin:${PATH}"
}

teardown() {
  if [ -e "${gh_dir}/graphql" ]; then
    echo "lock.sh made GraphQL-backed calls:" >&2
    cat "${gh_dir}/graphql" >&2
    return 1
  fi
}

# One closed pull request of the branch, as the REST pulls endpoint lists it.
merged_pull_at() {
  printf '{"head":{"sha":"%s"},"merged_at":"2026-12-01T00:00:00Z"}' "$1"
}

closed_unmerged_pull_at() {
  printf '{"head":{"sha":"%s"},"merged_at":null}' "$1"
}

# Creates feat/issue-7 on origin at the head of main, as a person's earlier run or oe would have.
branch_on_origin() {
  git -C "${repo}" push -q origin main:refs/heads/feat/issue-7
}

origin_head_of() {
  git -C "${origin}" rev-parse "refs/heads/$1"
}

@test "creates feat/issue-<N> on origin at the base head when it is absent" {
  run bash "${target}" 7 main
  [ "${status}" -eq 0 ]
  [ "${output}" = "locked	feat/issue-7" ]
  [ "$(origin_head_of feat/issue-7)" = "$(origin_head_of main)" ]
}

@test "returns Busy naming the branch when a second run takes the same Issue" {
  bash "${target}" 7 main
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
  [[ "${output}" == *"branch=feat/issue-7"* ]]
}

@test "leaves the existing branch where it was when it returns Busy" {
  git -C "${repo}" -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t commit -q --allow-empty -m ahead
  git -C "${repo}" push -q origin HEAD:refs/heads/feat/issue-7
  ahead="$(origin_head_of feat/issue-7)"
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
  [ "$(origin_head_of feat/issue-7)" = "${ahead}" ]
}

@test "returns Busy for a branch that still sits at the base head" {
  branch_on_origin
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
  [[ "${output}" == *"branch=feat/issue-7"* ]]
}

@test "names the worktree holding the branch on this host when Busy" {
  branch_on_origin
  git -C "${repo}" worktree add -q "${work}/wt" -b feat/issue-7 main
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
  [[ "${output}" == *"worktree=$(cd "${work}/wt" && pwd -P)"* ]]
}

@test "names no worktree when none on this host holds the branch" {
  branch_on_origin
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
  [[ "${output}" != *"worktree="* ]]
}

@test "returns the merged signal when the branch's pull request merged and the Issue is open" {
  branch_on_origin
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  run bash "${target}" 7 main
  [ "${status}" -eq 10 ]
  [[ "${output}" == *"branch=feat/issue-7"* ]]
}

@test "returns Busy for a merged branch whose Issue is closed" {
  branch_on_origin
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  echo '{"state":"closed"}' >"${gh_dir}/issue.json"
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
}

@test "returns the merged signal when the merged pull request is listed on a later page" {
  branch_on_origin
  echo "[$(closed_unmerged_pull_at 1111111111111111111111111111111111111111)]" >"${gh_dir}/pulls.1.json"
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.2.json"
  run bash "${target}" 7 main
  [ "${status}" -eq 10 ]
}

@test "returns Busy when the pull request at the branch head was closed without merging" {
  branch_on_origin
  echo "[$(closed_unmerged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
}

@test "ends with an error when reading the branch's pull requests fails" {
  branch_on_origin
  : >"${gh_dir}/fail.pulls"
  run bash "${target}" 7 main
  [ "${status}" -eq 2 ]
}

@test "ends with an error when reading the Issue of a merged branch fails" {
  branch_on_origin
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  : >"${gh_dir}/fail.issue"
  run bash "${target}" 7 main
  [ "${status}" -eq 2 ]
}

@test "ends with an error and creates nothing when origin is unreachable" {
  git -C "${repo}" remote set-url origin "${work}/missing.git"
  run bash "${target}" 7 main
  [ "${status}" -eq 2 ]
  [ ! -e "${origin}/refs/heads/feat/issue-7" ]
}

@test "ends with an error when the base branch is not on origin" {
  run bash "${target}" 7 nope
  [ "${status}" -eq 2 ]
  [ -z "$(git -C "${origin}" for-each-ref refs/heads/feat)" ]
}

@test "rejects an invalid issue number" {
  run bash "${target}" 0 main
  [ "${status}" -eq 2 ]
  run bash "${target}" abc main
  [ "${status}" -eq 2 ]
}

@test "uses the Issue branch name that oe gives an Issue branch" {
  prefix="$(sed -n 's/^branch_prefix=//p' "${BATS_TEST_DIRNAME}/../../orchestrate-epic/scripts/oe-config.sh")"
  [ "${prefix}" = "feat/issue-" ]
  run bash "${target}" 7 main
  [ "${output}" = "locked	${prefix}7" ]
}

@test "returns Busy when another run creates the branch at the same head after this run read it as absent" {
  real_git="$(command -v git)"
  # The other run's push lands between this run's read and its own push.
  cat >"${work}/bin/git" <<WRAP
#!/usr/bin/env bash
if [ "\$1" = push ] && [ ! -e "${work}/raced" ]; then
  : >"${work}/raced"
  "${real_git}" push -q origin main:refs/heads/feat/issue-7
fi
exec "${real_git}" "\$@"
WRAP
  chmod +x "${work}/bin/git"
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
  [[ "${output}" == *"branch=feat/issue-7"* ]]
}

@test "returns Busy for a recreated branch whose name an earlier merged pull request also had" {
  branch_on_origin
  echo "[$(merged_pull_at 1111111111111111111111111111111111111111)]" >"${gh_dir}/pulls.1.json"
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
}
