#!/usr/bin/env bash
# Takes the Lock on a GitHub Issue: its fixed-name branch feat/issue-<N> on origin, the name orchestrate-epic's oe worktree gives an Issue branch.
# The branch is created at the head of <base-branch> only when it is absent, in one push that fails when it exists,
# so one Issue has one branch at a time. When the branch exists, nothing is written and the exit code says why.
# Usage: lock.sh <issue> <base-branch>
# Run from inside the repository. Stdout holds one line, `locked<TAB><branch>`, or the lines of the stop:
# `branch=<name>`, then `worktree=<path>` when a worktree of this clone holds the branch.
# Exit: 0 locked, 10 the branch exists, its pull request is merged, and the Issue is open,
# 20 the branch exists, so the Issue is Busy, 2 error.
set -uo pipefail

issue="${1:-}"
base="${2:-}"

die() {
  echo "$1" >&2
  exit 2
}

[[ "${issue}" =~ ^[1-9][0-9]*$ ]] || die "Invalid issue number: ${issue:-<none>}"
[[ -n "${base}" ]] || die "Missing base branch"
git rev-parse --git-dir >/dev/null 2>&1 || die "Not inside a Git repository"

branch="feat/issue-${issue}"
ref="refs/heads/${branch}"

git fetch -q origin "${base}" 2>/dev/null || die "Fetching ${base} from origin failed"

# Only a push that creates the branch counts as taking the Lock. Git reports a push of the commit a branch already
# points to as up to date and exits 0, so the exit code cannot tell this run from one that created the branch at the
# same head a moment earlier, as a second run does. The porcelain flag `*` marks a created ref.
pushed="$(git push --porcelain --force-with-lease="${ref}:" origin "FETCH_HEAD:${ref}" 2>/dev/null)"
if [[ "${pushed}" == *$'\n*\t'* ]]; then
  printf 'locked\t%s\n' "${branch}"
  exit 0
fi

# Not created by this run: tell an existing branch from an unreachable origin or any other cause.
head_sha="$(git ls-remote --heads origin "${ref}" 2>/dev/null | cut -f1)" || die "Reading ${branch} from origin failed"
[[ -n "${head_sha}" ]] || die "Creating ${branch} on origin failed"

echo "branch=${branch}"
# A block git marks prunable, whose directory was deleted without git worktree remove, holds no work and is skipped.
worktree="$(git worktree list --porcelain | awk -v ref="${ref}" 'function emit() { if (branch == ref && !prunable) { print path; found = 1; exit } }
  $1 == "worktree" { emit(); path = substr($0, 10); branch = ""; prunable = 0 }
  $1 == "branch" { branch = $2 }
  $1 == "prunable" { prunable = 1 }
  END { if (!found) emit() }')"
[[ -z "${worktree}" ]] || echo "worktree=${worktree}"

# A merged pull request ends the unit only when it merged the branch as it stands now: GitHub keeps a merged pull
# request under its branch name after the branch is deleted and created again, and that branch is held by a new run.
# A squash merge leaves the Issue open when the unit did not finish it; the caller decides what comes next.
# Each read goes through REST first, and through GraphQL only when REST fails on its rate limit: the two limits run out
# apart, and REST comes first because the GraphQL one is what most gh commands spend.
# Any other REST failure stops the Lock as before, since GraphQL would not fix it.
# Ask gh for the repository URL without opening a browser or spending either API limit.
repo_url="$(GH_BROWSER='echo' gh browse 2>/dev/null)" || die "Determining the GitHub repository failed"
repository="${repo_url#https://}"
host="${repository%%/*}"
repo="${repository#*/}"
owner="${repo%%/*}"

err="$(mktemp)" || die "Creating a temporary file failed"
trap 'rm -f "${err}"' EXIT
rest_limited() { grep -qi 'rate limit' "${err}"; }

if ! merged="$(gh api --hostname "${host}" --paginate "repos/${repo}/pulls?head=${owner}:${branch}&state=closed&per_page=100" \
  --jq '.[] | select(.merged_at != null) | .head.sha' 2>"${err}")"; then
  rest_limited || die "Reading pull requests of ${branch} failed"
  # GraphQL's head branch filter includes forks; drop them to match the REST read.
  # shellcheck disable=SC2016 # The GraphQL variables belong to the query.
  merged="$(gh api graphql --hostname "${host}" --paginate \
    -f owner="${owner}" -f repo="${repo#*/}" -f branch="${branch}" \
    -f query='
      query($owner: String!, $repo: String!, $branch: String!, $endCursor: String) {
        repository(owner: $owner, name: $repo) {
          pullRequests(headRefName: $branch, states: [MERGED], first: 100, after: $endCursor) {
            nodes { headRefOid isCrossRepository }
            pageInfo { hasNextPage endCursor }
          }
        }
      }' \
    --jq '.data.repository.pullRequests.nodes[] | select(.isCrossRepository | not) | .headRefOid' 2>/dev/null)" ||
    die "Reading pull requests of ${branch} failed"
fi
if grep -qx "${head_sha}" <<<"${merged}"; then
  if ! state="$(gh api --hostname "${host}" "repos/${repo}/issues/${issue}" --jq .state 2>"${err}")"; then
    rest_limited || die "Reading Issue ${issue} failed"
    state="$(gh issue view "${issue}" --repo "${repository}" --json state --jq '.state | ascii_downcase' 2>/dev/null)" ||
      die "Reading Issue ${issue} failed"
  fi
  [[ "${state}" == open ]] && exit 10
fi
exit 20
