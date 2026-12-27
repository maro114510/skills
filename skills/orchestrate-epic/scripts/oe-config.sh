# shellcheck shell=bash
# The limits, names, and shared reads that every oe subcommand uses.
# Each subcommand sources this file, so a reader and a writer never disagree on a limit or a name.
#
# | Name | Value | Meaning |
# |---|---|---|
# | no_checks_grace | 600 | Seconds a commit may go without checks before its CI counts as missing |
# | marker_ttl | 7800 | Seconds a working marker with no end time stays live without a result: agent_limit, then 10 minutes to stop the agent and retry its end record, so it covers only a host that stopped with its agents |
# | agent_limit | 7200 | Seconds by the wall clock after which a watcher stops its agent |
# | watch_interval | 30 | Seconds between two reads of the wall clock in a watcher |
# | start_wait | 10 | Seconds oe start waits for the watcher to take over the run record, before it returns |
# | kill_grace | 30 | Seconds a watcher waits after signalling the agent's process group to terminate before it kills the group |
# | end_retry_window | 300 | Seconds a watcher keeps running oe end again while it fails |
# | end_retry_interval | 30 | Seconds between two runs of oe end in a watcher |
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
marker_ttl=7800
agent_limit=7200
watch_interval=30
start_wait=10
kill_grace=30
end_retry_window=300
end_retry_interval=30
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

# The variable each harness sets in the shell it runs commands in, and the harness it names.
harness_variables=(CLAUDECODE:claude OPENCODE_SESSION_ID:opencode DSH_SESSION_ID:dsh)

# Prints the harness the session runs in, from the variable it set, as claude, opencode, or dsh.
# Returns 1 with the reason on stderr when no harness variable is set, or more than one is, because then
# the harness the session runs in is unknown.
session_harness() {
  local entry name harnesses=() names=()
  for entry in "${harness_variables[@]}"; do
    name="${entry%%:*}"
    if [[ -n "${!name:-}" ]]; then
      harnesses+=("${entry##*:}")
      names+=("${name}")
    fi
  done
  case ${#harnesses[@]} in
  1) printf '%s\n' "${harnesses[0]}" ;;
  0)
    echo "oe: no harness variable is set, so there is no harness to run the agent in. Claude Code sets CLAUDECODE, OpenCode sets OPENCODE_SESSION_ID, and DeepSeek Harness sets DSH_SESSION_ID" >&2
    return 1
    ;;
  *)
    echo "oe: more than one harness variable is set (${names[*]}), so the harness the session runs in is unknown" >&2
    return 1
    ;;
  esac
}

# Prints the session ID the harness set, or nothing when it set none.
# The first set among OE_SESSION_ID, CLAUDE_CODE_SESSION_ID, CODEX_THREAD_ID, DSH_SESSION_ID, and OPENCODE_SESSION_ID wins.
# A value valid_session_id refuses reads as empty.
harness_session_id() {
  local name
  for name in OE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID OPENCODE_SESSION_ID; do
    if [[ -n "${!name:-}" ]]; then
      valid_session_id "${!name}" && printf '%s\n' "${!name}"
      return 0
    fi
  done
}

# Sets agent_argv to the non-interactive command of harness $1 for role $2, to which the prompt is appended as the last argument.
# Each grants every permission the harness can grant without a person, so no harness setting has to allow the agents' tools.
# Only the Claude Code Verifier reads just the user's settings, so the branch under work never configures its own judge.
# The same flag also skips the repository's CLAUDE.md, CLAUDE.local.md, .claude/rules, and project skills, commands,
# and subagents.
agent_command() {
  case "$1" in
  claude)
    agent_argv=(claude -p --dangerously-skip-permissions)
    [[ "$2" == owner ]] || agent_argv+=(--setting-sources user)
    ;;
  opencode) agent_argv=(opencode run --standalone --auto) ;;
  dsh) agent_argv=(dsh --profile headless --permission-mode danger-full-access --approval-policy never) ;;
  *) return 1 ;;
  esac
}

# Prints the directory that holds one run record per Issue whose watcher runs, under the worktree root.
run_root() {
  local root
  root="$(worktree_root)" || return 1
  printf '%s/.oe-runs' "${root}"
}

# Prints the directory that holds each start's run log, under the worktree root.
log_root() {
  local root
  root="$(worktree_root)" || return 1
  printf '%s/.oe-logs' "${root}"
}

# Prints the file name of the run log of start $2 on Issue $1, in the directory log_root prints.
run_log_name() {
  printf 'issue-%s-%s.log' "$1" "$2"
}

# Succeeds when $1 is a session ID in the form the working marker and every record oe writes hold it.
# A space, a control character, or a dash pair could end or break a hidden line, and a slash could name a path,
# which a public repository would publish.
valid_session_id() {
  [[ "$1" =~ ^[A-Za-z0-9._:-]+$ && "$1" != *--* ]]
}

# Succeeds when a process of the run record in directory $1 still runs: the oe start that made it, its watcher, or the agent's process group.
run_record_live() {
  local f pid
  for f in owner watcher; do
    [[ -f "$1/${f}" ]] && pid="$(<"$1/${f}")" && [[ "${pid}" =~ ^[0-9]+$ ]] && kill -0 "${pid}" 2>/dev/null && return 0
  done
  [[ -f "$1/agent" ]] && pid="$(<"$1/agent")" && [[ "${pid}" =~ ^[0-9]+$ ]] && kill -0 -- "-${pid}" 2>/dev/null && return 0
  return 1
}

# Prints the marker that starts the body of a record of kind $1, such as hold.
# It must equal marker($kind) in oe-records.jq, which reads what this writes.
record_marker() {
  printf '<!-- oe:%s -->' "$1"
}

# Prints, with a leading newline, the hidden line that names the session running this command and its harness,
# for the line after the marker of a record the session writes, or nothing when neither is known.
# Each is left out when unknown, so a session whose harness oe cannot run agents in still writes its record.
session_line() {
  local fields=() id harness
  id="$(harness_session_id)"
  [[ -z "${id}" ]] || fields+=("session=${id}")
  harness="$(session_harness 2>/dev/null)" && fields+=("harness=${harness}")
  ((${#fields[@]} == 0)) || printf '\n<!-- %s -->' "${fields[*]}"
}

# Prints all Issue comments in the shape oe-records.jq reads, including the REST spelling of a Bot login.
read_issue_comments() {
  local repo="$1" n="$2" comments
  comments="$(gh_read api "repos/${repo}/issues/${n}/comments?per_page=100" --paginate --jq '.[]')" || return 1
  jq -cs 'map({authorAssociation: .author_association, body, url: .html_url, createdAt: .created_at,
      author: {login: ((.user.login // "") | sub("\\[bot\\]$"; "")), __typename: (.user.type // "User")}})' <<<"${comments}"
}

# Prints the verify statuses of commit $3 in repository $2 other than pending, newest first as GitHub sends them, for latest_verdict in oe-facts.jq to choose from.
# Each is one line of its state, its time, and whether it is a success that verified something, true or false, separated by tabs.
# A success whose description says nothing was verified, as oe verdict writes it, is no success that verified something.
# $1 is the command that reads: gh, or gh_read to bound the read.
verify_statuses() {
  "$1" api "repos/$2/commits/$3/statuses?per_page=100" --paginate \
    --jq '.[] | select(.context == "'"${verify_context}"'" and .state != "pending")
      | "\(.state)\t\(.created_at)\t\(.state == "success" and ((.description // "") | contains("nothing was verified") | not))"'
}

# Prints the epoch seconds of the latest push of commit $4 to branch $3 in repository $2, for push_time in oe-facts.jq.
# Prints nothing when repository activity does not list that push.
# $1 is the command that reads: gh, or gh_read to bound the read.
pushed_at() {
  "$1" api "repos/$2/activity?ref=refs/heads/$3&per_page=100" \
    --jq '[.[] | select(.after == "'"$4"'")] | first | .timestamp // empty | sub("\\.[0-9]+"; "") | fromdateiso8601'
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

# Succeeds unless git config skills.oe.markReady is set to false, the one reader of that key, so a clone that opts
# out never has a PR's draft state changed by oe. Any other value leaves it on.
mark_ready_enabled() {
  [[ "$(git config --get skills.oe.markReady 2>/dev/null)" != false ]]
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
