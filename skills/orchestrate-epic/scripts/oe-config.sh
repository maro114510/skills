# shellcheck shell=bash
# The limits, names, and shared reads that every oe subcommand uses.
# Each subcommand sources this file, so a reader and a writer never disagree on a limit or a name.
#
# | Name | Value | Meaning |
# |---|---|---|
# | no_checks_grace | 600 | Seconds a commit may go without checks before its CI counts as missing |
# | marker_ttl | 21600 | Seconds a working marker with no end time stays live without a result, which covers only a session that died with its agents |
# | marker_grace | wait_interval | Seconds a working marker with an end time stays live without a result after its end, one poll interval, so a push or a verdict that GitHub shows late is not held |
# | repair_cap | 3 | Commits of a PR with a failed check, since the latest answer, that hold the Issue |
# | verify_context | oe/verify | The commit status context that holds the verdict |
# | branch_prefix | feat/issue- | The prefix of an Issue branch, followed by the Issue number |
# | wait_timeout | 540 | Seconds one oe wait call waits for oe ready's output to change, under the 10-minute limit Claude Code puts on a background command |
# | wait_interval | 120 | Seconds between two oe ready runs inside oe wait |
# | read_timeout | 60 | Seconds one GitHub read in oe ready or oe wait may take before it fails, so a poll whose reads hang, oe ready's read and the rate_limit read, fits in one wait_interval |
#
# oe-records.jq defines which comments count as records when oe reads them.
# shellcheck disable=SC2034 # The sourcing subcommand reads these.
no_checks_grace=600
marker_ttl=21600
repair_cap=3
verify_context=oe/verify
branch_prefix=feat/issue-
wait_timeout=540
wait_interval=120
marker_grace="${wait_interval}"
read_timeout=60

# Prints the current epoch seconds, from OE_NOW when set to a nonempty value.
oe_now() {
  local now
  now="${OE_NOW:-$(date -u +%s)}"
  [[ "${now}" =~ ^[0-9]+$ ]] || return 1
  printf '%s\n' "${now}"
}

# Prints the definitions required by oe-marker.jq. Pass $1 to reuse a validated clock across reads.
# Otherwise jq resolves the clock only if now_s is used, so oe end can parse markers without reading the clock.
marker_jq_prelude() {
  local deferred_clock='env.OE_NOW // ""
    | if . == "" then now | floor
      elif test("\\A[0-9]+\\z") then tonumber
      else error("OE_NOW must be epoch seconds") end'
  printf 'def now_s: %s; def marker_ttl: %s; def marker_grace: %s;\n' \
    "${1:-${deferred_clock}}" "${marker_ttl}" "${marker_grace}"
}

# Runs gh with the arguments given, and fails as a failed read does when gh has not returned within OE_READ_TIMEOUT seconds, read_timeout by default.
# gh sets no time limit on a read, so a connection GitHub never answers would otherwise hold the caller for hours.
# The watcher exits 0 only when it killed gh, so a read that returns just as the limit passes keeps its own exit code.
gh_read() {
  local limit="${OE_READ_TIMEOUT:-${read_timeout}}" pid watcher rc
  gh "$@" &
  pid=$!
  (
    sleep "${limit}" &
    trap 'kill $! 2>/dev/null; exit 1' TERM
    wait $!
    kill "${pid}" 2>/dev/null
  ) >/dev/null 2>&1 &
  watcher=$!
  wait "${pid}"
  rc=$?
  kill "${watcher}" 2>/dev/null
  if wait "${watcher}"; then
    echo "gh: no response within ${limit} seconds" >&2
    return 1
  fi
  return "${rc}"
}

# Prints the oe end command for Issue $3 of repository $2, with start time $4 and start ID $5.
# The path to the oe in directory $1 is quoted so a shell reads it back unchanged.
end_command() {
  local q="'\\''"
  printf "bash '%s' end %s %s %s %s" "${1//\'/${q}}/oe" "$2" "$3" "$4" "$5"
}

# Prints the marker that starts the body of a record of kind $1, such as hold.
# It must equal marker($kind) in oe-records.jq, which reads what this writes.
record_marker() {
  printf '<!-- oe:%s -->' "$1"
}

# Prints all Issue comments in the shape oe-records.jq reads, including the REST spelling of a Bot login.
read_issue_comments() {
  local repo="$1" n="$2" comments
  comments="$(gh_read api "repos/${repo}/issues/${n}/comments?per_page=100" --paginate --jq '.[]')" || return 1
  jq -cs 'map({authorAssociation: .author_association, body, url: .html_url, createdAt: .created_at,
      author: {login: ((.user.login // "") | sub("\\[bot\\]$"; "")), __typename: (.user.type // "User")}})' <<<"${comments}"
}

# Prints the number and head SHA of the newest open PR from Issue branch $2 in repository $1, separated by a tab.
# Prints nothing when the branch has no open PR in that repository; a fork's PR never counts.
# Returns 1 with the reason on stderr when the read fails or is unreadable.
open_pr_head() {
  local repo="$1" branch="$2" prs number number_sha ghe
  ghe="$(mktemp)" || {
    echo "mktemp failed" >&2
    return 1
  }
  prs="$(gh api "repos/${repo}/pulls?state=open&head=${repo%%/*}:${branch}&per_page=100" --jq '.[]
    | select((.head.repo.full_name // "" | ascii_downcase) == ("'"${repo}"'" | ascii_downcase)
      and .head.ref == "'"${branch}"'")
    | "\(.number)\t\(.head.sha)"' 2>"${ghe}")" || {
    echo "pull request read for ${branch} failed: $(head -n1 "${ghe}")" >&2
    rm -f "${ghe}"
    return 1
  }
  rm -f "${ghe}"
  while IFS=$'\t' read -r number number_sha; do
    [[ -n "${number}" ]] || continue
    if ! [[ "${number}" =~ ^[1-9][0-9]*$ && "${number_sha}" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]]; then
      echo "pull request read for ${branch} unreadable" >&2
      return 1
    fi
    printf '%s\t%s\n' "${number}" "${number_sha}"
    return 0
  done <<<"${prs}"
}

# Prints the directory that holds the agents' worktrees: OE_WORKTREE_ROOT when set,
# and otherwise a sibling of the main checkout named after it with -oe appended.
# Returns 1 when the current directory is in no clone.
worktree_root() {
  local main
  main="$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')"
  [[ -n "${main}" ]] || return 1
  printf '%s' "${OE_WORKTREE_ROOT:-${main%/*}/${main##*/}-oe}"
}
