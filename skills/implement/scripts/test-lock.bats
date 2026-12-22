#!/usr/bin/env bats
# Tests for lock.sh, against a throwaway repo whose origin is a local bare repo and a fake gh.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  # The developer's own git config and hooks must not reach the repositories built here.
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
  export GH_HOST=github.com
  unset GH_REPO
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
  # The fake gh answers from files in ${gh_dir}, through REST and through GraphQL alike:
  # pulls.<page>.json holds one REST page of the branch's closed pull requests in this repository,
  # forks.json the merged pull requests from forks whose head branch has the same name, which only GraphQL lists,
  # and issue.json the Issue.
  # A file exhausted.rest or exhausted.graphql makes every call of that API fail on the rate limit,
  # exhausted.rest.issue only the Issue's REST read,
  # and fail.pulls or fail.issue makes that REST read fail for another reason.
  # A GraphQL-backed call fails the test in teardown unless the same read through REST failed on the rate limit first.
  gh_dir="${work}/gh"
  mkdir -p "${work}/bin" "${gh_dir}"
  echo '[]' >"${gh_dir}/pulls.1.json"
  echo '[]' >"${gh_dir}/forks.json"
  echo '{"state":"open"}' >"${gh_dir}/issue.json"
  cat >"${work}/bin/gh" <<'GH'
#!/usr/bin/env bash
d="${FAKE_GH_DIR}"
repository="${GH_REPO:-acme/widgets}"
[[ "${repository}" == */*/* ]] || repository="${GH_HOST}/${repository}"
call="$*"
case "$1" in
browse)
  [ "${GH_BROWSER:-}" = echo ] || exit 2
  printf 'https://%s\n' "${repository}"
  exit 0
  ;;
api) cmd=api && shift ;;
*) cmd="$1 $2" && shift 2 ;;
esac
target="" filter="." paginate="" hostname="${GH_HOST}" selected_repo="" fields="" branch="" owner="" repo=""
while [ $# -gt 0 ]; do
  case "$1" in
  --jq) filter="$2" && shift ;;
  --hostname) hostname="$2" && shift ;;
  --repo) selected_repo="$2" && shift ;;
  --json) fields="$2" && shift ;;
  --paginate) paginate=1 ;;
  -f)
    case "$2" in
    branch=*) branch="${2#branch=}" ;;
    owner=*) owner="${2#owner=}" ;;
    repo=*) repo="${2#repo=}" ;;
    esac
    shift
    ;;
  -*) ;;
  *) target="$1" ;;
  esac
  shift
done
[ "${cmd}" != api ] || [ "${hostname}" = "${repository%%/*}" ] || exit 1
[ "${cmd}" = api ] && [ "${target}" = graphql ] && cmd="api graphql"
case "${cmd}" in
"api graphql" | "issue view")
  read=pulls
  [ "${cmd}" != "issue view" ] || read=issue
  [ -e "${d}/rest-limited.${read}" ] || echo "${call}" >>"${d}/violations"
  if [ -e "${d}/exhausted.graphql" ]; then
    echo "GraphQL: API rate limit already exceeded for user ID 1." >&2
    exit 1
  fi
  ;;
api)
  read="other"
  case "${target}" in
  "repos/acme/widgets/pulls?"*) read=pulls ;;
  "repos/acme/widgets/issues/"*) read=issue ;;
  esac
  if [ -e "${d}/exhausted.rest" ] || [ -e "${d}/exhausted.rest.${read}" ]; then
    : >"${d}/rest-limited.${read}"
    echo "gh: API rate limit exceeded for user ID 1. (HTTP 403)" >&2
    exit 1
  fi
  if [ -e "${d}/fail.${read}" ]; then
    echo "gh: Bad Gateway (HTTP 502)" >&2
    exit 1
  fi
  ;;
*) exit 2 ;;
esac
# Keeps only the fields a --json flag asked for, as gh does.
pick() { jq --arg f "${fields}" 'map(with_entries(select(.key as $k | $f | split(",") | index($k))))'; }
case "${cmd}" in
api)
  case "${target}" in
  # Without state=closed the endpoint lists only open pull requests, so a merged one never shows.
  "repos/acme/widgets/pulls?"*"head=acme:feat/issue-7"*"state=closed"* | "repos/acme/widgets/pulls?"*"state=closed"*"head=acme:feat/issue-7"*)
    for page in "${d}"/pulls.*.json; do
      jq -r "${filter}" "${page}" || exit 1
      [ -n "${paginate}" ] || break
    done
    ;;
  "repos/acme/widgets/pulls?"*) echo '[]' | jq -r "${filter}" ;;
  "repos/acme/widgets/issues/7") jq -r "${filter}" "${d}/issue.json" ;;
  *) exit 2 ;;
  esac
  ;;
"api graphql")
  [ "${branch}" = feat/issue-7 ] && [ "${owner}/${repo}" = acme/widgets ] || exit 2
  forks="${d}/forks.json"
  for page in "${d}"/pulls.*.json; do
    jq -rs "{
      data: {repository: {pullRequests: {nodes:
        (.[0] | map(select(.merged_at != null) | {headRefOid: .head.sha, isCrossRepository: false}))
        + (.[1] // [] | map({headRefOid: .head.sha, isCrossRepository: true}))
      }}}
    } | ${filter}" "${page}" "${forks}" || exit 1
    [ -n "${paginate}" ] || break
    forks=/dev/null
  done
  ;;
"issue view")
  [ "${target}" = 7 ] && [ "${selected_repo}" = "${repository}" ] || exit 2
  jq '[{state: (.state | ascii_upcase)}]' "${d}/issue.json" | pick | jq -r ".[0] | ${filter}"
  ;;
*) exit 2 ;;
esac
GH
  chmod +x "${work}/bin/gh"
  export FAKE_GH_DIR="${gh_dir}" PATH="${work}/bin:${PATH}"
}

teardown() {
  if [ -e "${gh_dir}/violations" ]; then
    echo "lock.sh made GraphQL-backed calls while REST answered:" >&2
    cat "${gh_dir}/violations" >&2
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

rest_exhausted() {
  : >"${gh_dir}/exhausted.rest"
}

graphql_exhausted() {
  : >"${gh_dir}/exhausted.graphql"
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

@test "names no worktree when the only one holding the branch had its directory deleted without git worktree remove" {
  branch_on_origin
  git -C "${repo}" worktree add -q "${work}/wt" -b feat/issue-7 main
  rm -rf "${work}/wt"
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
  [[ "${output}" == *"branch=feat/issue-7"* ]]
  [[ "${output}" != *"worktree="* ]]
}

@test "names the live worktree when another one holding the branch had its directory deleted" {
  branch_on_origin
  git -C "${repo}" worktree add -q "${work}/deleted" -b feat/issue-7 main
  git -C "${repo}" worktree add -q --force "${work}/live" feat/issue-7
  rm -rf "${work}/deleted"
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
  [[ "${output}" == *"worktree=$(cd "${work}/live" && pwd -P)"* ]]
}

@test "returns the merged signal when the branch's pull request merged and the Issue is open" {
  branch_on_origin
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  graphql_exhausted
  run bash "${target}" 7 main
  [ "${status}" -eq 10 ]
  [[ "${output}" == *"branch=feat/issue-7"* ]]
}

@test "returns Busy for a merged branch whose Issue is closed" {
  branch_on_origin
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  echo '{"state":"closed"}' >"${gh_dir}/issue.json"
  graphql_exhausted
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
}

@test "returns the merged signal through GraphQL when the REST rate limit is spent" {
  branch_on_origin
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  rest_exhausted
  run bash "${target}" 7 main
  [ "${status}" -eq 10 ]
  [[ "${output}" == *"branch=feat/issue-7"* ]]
}

@test "returns Busy through GraphQL for a merged branch whose Issue is closed when the REST rate limit is spent" {
  branch_on_origin
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  echo '{"state":"closed"}' >"${gh_dir}/issue.json"
  rest_exhausted
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
}

@test "returns the merged signal through GraphQL when the matching pull request is on a later page" {
  branch_on_origin
  merged_pull_at 1111111111111111111111111111111111111111 | jq '. as $pull | [range(100) | $pull]' >"${gh_dir}/pulls.1.json"
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.2.json"
  rest_exhausted
  run env GH_REPO=github.example.invalid/acme/widgets bash "${target}" 7 main
  [ "${status}" -eq 10 ]
}

@test "returns Busy through GraphQL for a recreated branch whose name an earlier merged pull request also had" {
  branch_on_origin
  echo "[$(merged_pull_at 1111111111111111111111111111111111111111)]" >"${gh_dir}/pulls.1.json"
  rest_exhausted
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
}

@test "returns Busy through GraphQL when only a fork's pull request of the same branch name merged at the head" {
  branch_on_origin
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/forks.json"
  rest_exhausted
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
}

@test "reads the Issue through GraphQL when only the Issue's REST read hits the rate limit" {
  branch_on_origin
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  : >"${gh_dir}/exhausted.rest.issue"
  run bash "${target}" 7 main
  [ "${status}" -eq 10 ]
}

@test "ends with an error when both the REST and the GraphQL rate limits are spent" {
  branch_on_origin
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  rest_exhausted
  graphql_exhausted
  run bash "${target}" 7 main
  [ "${status}" -eq 2 ]
}

@test "ends with an error when the Issue's REST read hits the rate limit and GraphQL is spent too" {
  branch_on_origin
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  : >"${gh_dir}/exhausted.rest.issue"
  graphql_exhausted
  run bash "${target}" 7 main
  [ "${status}" -eq 2 ]
}

@test "returns the merged signal when the merged pull request is listed on a later page" {
  branch_on_origin
  echo "[$(closed_unmerged_pull_at 1111111111111111111111111111111111111111)]" >"${gh_dir}/pulls.1.json"
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.2.json"
  run bash "${target}" 7 main
  [ "${status}" -eq 10 ]
}

@test "uses the Enterprise repository host for both REST reads when GitHub.com is the CLI default" {
  branch_on_origin
  echo "[$(merged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  run env GH_REPO=github.example.invalid/acme/widgets bash "${target}" 7 main
  [ "${status}" -eq 10 ]
}

@test "returns Busy when the pull request at the branch head was closed without merging" {
  branch_on_origin
  echo "[$(closed_unmerged_pull_at "$(origin_head_of feat/issue-7)")]" >"${gh_dir}/pulls.1.json"
  run bash "${target}" 7 main
  [ "${status}" -eq 20 ]
}

@test "ends with an error and tries no GraphQL when the REST read of pull requests fails for a reason other than the rate limit" {
  branch_on_origin
  : >"${gh_dir}/fail.pulls"
  run bash "${target}" 7 main
  [ "${status}" -eq 2 ]
}

@test "ends with an error and tries no GraphQL when the REST read of the Issue fails for a reason other than the rate limit" {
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
