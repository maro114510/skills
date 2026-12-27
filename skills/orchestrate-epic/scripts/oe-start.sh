#!/usr/bin/env bash
# oe start
#
# Runs every step that starts an agent for one Issue, then starts the agent under a watcher, as
# docs/design/orchestrate-epic.md Agent process says.
# The steps live here, not in SKILL.md, so a session that lost the skill to a compaction still starts agents correctly.
#
# Usage
#
#   oe start owner <owner/repo> <issue-number> [<reason>]
#   oe start verifier <owner/repo> <issue-number>
#
# - Run it from the shared checkout, as oe worktree requires, in the shell of the harness the session runs in.
# - oe ready prints this command, filled in, as the fourth field of each line that starts an agent.
#
# | Role | Steps, in order | Agent's skill |
# |---|---|---|
# | owner | the run record, oe worktree add, oe brief owner, the PR's conversion to a draft, the working marker, the watcher | pr-owner |
# | verifier | the run record, oe worktree add --detach, oe brief verifier, the working marker with the worktree's SHA, the watcher | pr-verify |
#
# - The harness is the one whose variable session_harness in oe-config.sh finds. With none or more than one,
#   or without the harness's command, perl, or lsof on PATH, nothing starts and the run exits 3.
# - The run record is a directory per Issue under run_root in oe-config.sh. Creating it is what claims the Issue
#   on this host: while a process it names still runs, nothing starts and the run exits 5. A lock file beside
#   run_root is held while a start reads, replaces, or creates a record, so of two starts at once only one claims it.
# - The working marker is one hidden line at the end of the Issue body, replacing any earlier one:
#
#   <!-- oe:working role=<owner|verifier> at=<UTC start time> [sha=<SHA>] [session=<ID>] [drafted=<UTC conversion time>] start=<start ID> -->
#
#   oe ready reads it as the docs/design/orchestrate-epic.md Source of Truth says, and the session ID is there only for a person to trace.
# - An Owner start converts the Issue branch's open PR to a draft when it is ready for review, and drafted is the time of the
#   conversion. Every later start of either role carries the earlier marker's drafted over, so oe tells its own conversion from
#   the person's. A conversion, or the read before it, that fails is reported on stderr and never stops the start. With git config
#   skills.oe.markReady set to false, as mark_ready_enabled in oe-config.sh reads it, oe start changes no draft state.
# - The marker is written after every other step that can fail, and the watcher starts right after it, so a failed start leaves no marker.
# - The watcher, oe-watch.sh, runs in a process session of its own, so stopping the session stops neither it nor the agent.
#   It runs the agent with the prompt, and records the agent's end through oe end.
# - OE_START_WAIT replaces start_wait, the seconds oe start waits for the watcher to take over the run record, for tests.
# - Under DeepSeek Harness, the run record also holds session-store.yml, the overlay that moves the agent's sessions
#   to issue-<n>-<start ID>.sessions beside the run log. Nothing removes that store, as nothing removes the run log.
# - The first step that fails ends the run with its exit code, and removes the worktree and the run record this run created.
#
# Output
#
# - On success, one line naming the role, the Issue, the start ID, and the run log the watcher writes.
# - The steps' own output is dropped on success, and goes to stderr when a step fails.
#
# Exit codes
#
# | Code | Meaning |
# |---|---|
# | 0 | The agent started under its watcher |
# | 1 | A GitHub read or write, Git, or the watcher's launch failed |
# | 2 | The arguments are invalid |
# | 3 | A cause every retry meets until a person fixes it: no harness to run the agent in, its command, perl, or lsof missing from PATH, the Bot settings refuse, the agent's SKILL.md is missing, or the worktree path or the Issue branch is held by something oe did not create |
# | 4 | A state change: the Verifier's head moved |
# | 5 | An earlier start for the Issue still runs on this host |
set -uo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-bot.sh"

usage() {
  echo "$1" >&2
  echo "Usage: oe start owner <owner/repo> <issue-number> [<reason>]" >&2
  echo "       oe start verifier <owner/repo> <issue-number>" >&2
  exit 2
}

fail() {
  echo "oe start: $1" >&2
  exit 1
}

[[ $# -ge 3 ]] || usage "Expected a role, <owner/repo>, and <issue-number>"
role="$1"
repo="$2"
n="$3"
shift 3
[[ "${repo}" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "Invalid repository: ${repo}"
[[ "${n}" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Issue number: ${n}"
reason=""
case "${role}" in
owner)
  [[ $# -le 1 ]] || usage "Expected at most one <reason>"
  reason="${1:-}"
  ;;
verifier)
  [[ $# -eq 0 ]] || usage "A Verifier takes no reason"
  ;;
*) usage "Unknown role: ${role}" ;;
esac
now="${OE_NOW:-$(date -u +%s)}"
[[ "${now}" =~ ^[0-9]+$ ]] || usage "OE_NOW must be epoch seconds"
[[ -z "${OE_START_WAIT:-}" || "${OE_START_WAIT}" =~ ^[1-9][0-9]*$ ]] || usage "OE_START_WAIT must be whole seconds above 0"
start_wait="${OE_START_WAIT:-${start_wait}}"
start_id="$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')" || fail "cannot generate a start ID"
[[ "${start_id}" =~ ^[0-9a-f]{32}$ ]] || fail "cannot generate a start ID"

# Ends the run with exit 3, for a cause every retry meets until a person fixes the host or the harness.
fail_until_fixed() {
  echo "oe start: $1" >&2
  exit 3
}

# The harness is checked before any step writes, so a session whose harness is unknown starts nothing.
harness="$(session_harness)" || exit 3
agent_command "${harness}" "${role}"
command -v "${agent_argv[0]}" >/dev/null || fail_until_fixed "${agent_argv[0]} is not on PATH, so there is no harness to run the agent in"
command -v perl >/dev/null || fail_until_fixed "perl is not on PATH, so no watcher can run the agent"
command -v lsof >/dev/null || fail_until_fixed "lsof is not on PATH, so no watcher can stop what an agent leaves running in its worktree"
# The agent keeps the session's own GitHub token, never the one the steps below mint, which expires within the hour.
session_token_set="${GH_TOKEN+set}"
session_token="${GH_TOKEN-}"

# A clone that opts in starts no agent when its Bot helper cannot mint a token: acting as the
# person instead would make the agent's work look like the person's.
bot_require_ready "${repo}" || {
  rc=$?
  echo "oe start: not starting an agent because the Bot identity is not ready" >&2
  exit "${rc}"
}

# The steps below write the branch and the assignee, so they take a Bot token; one that cannot be
# minted starts nothing instead of writing as the person.
bot_env_start "${repo}" || {
  echo "oe start: not starting an agent because the Bot token could not be minted" >&2
  exit 1
}

# The canonical path of the agent's SKILL.md, resolved before any step writes, so a missing skill starts nothing.
agent="pr-owner"
[[ "${role}" == owner ]] || agent="pr-verify"
skill="$(cd "${dir}/../../${agent}" 2>/dev/null && pwd -P)/SKILL.md"
[[ -f "${skill}" ]] || {
  echo "Cannot find ${agent}/SKILL.md next to orchestrate-epic" >&2
  exit 3
}
worktree=""
record=""
drafted=""
body=""
carried=""
bot="$(bot_def)" || fail "cannot read the Bot login"
marker_rules="${bot}"$'\n'"$(marker_jq_prelude)"$'\n'"$(<"${dir}/oe-records.jq")"$'\n'"$(<"${dir}/oe-marker.jq")" ||
  fail "cannot read the rules for the working marker"
err="$(mktemp)" || fail "mktemp failed"
# Removes the worktree and the run record this run created, when a step after them fails.
# shellcheck disable=SC2329 # invoked by the EXIT trap below
cleanup() {
  local rc=$?
  rm -f "${err}"
  if ((rc != 0)) && [[ -n "${worktree}" ]]; then
    bash "${dir}/oe" worktree remove "${n}" --start-id "${start_id}" >/dev/null 2>&1 || true
  fi
  if ((rc != 0)) && [[ -n "${record}" ]]; then
    rm -rf "${record}"
  fi
}
trap cleanup EXIT

# Claims the Issue on this host by creating its run record, so no second start replaces the worktree an agent uses.
# The lock is held from reading the record until it names this run, so a record another start has made but not yet
# written to is never taken for one left behind. flock ties the lock to the open file on descriptor 8, so it lasts
# until that is closed, and goes with this run if it dies. A record whose processes are all gone is left from a
# watcher that could not remove it, and is replaced.
runs="$(run_root)" || fail "cannot find the main checkout"
mkdir -p "${runs}" || fail "cannot create ${runs}"
exec 8>>"${runs}.lock" || fail "cannot open ${runs}.lock"
perl -MFcntl=:flock -e 'flock(STDIN, LOCK_EX) or die "flock: $!\n"' <&8 || fail "cannot lock ${runs}.lock"
if [[ -e "${runs}/issue-${n}" ]]; then
  if run_record_live "${runs}/issue-${n}"; then
    echo "oe start: an earlier start for Issue #${n} still runs on this host, as ${runs}/issue-${n} records" >&2
    exit 5
  fi
  rm -rf "${runs}/issue-${n}"
fi
mkdir "${runs}/issue-${n}" || fail "cannot create the run record ${runs}/issue-${n}"
record="${runs}/issue-${n}"
echo $$ >"${record}/owner" || fail "cannot write the run record ${record}"
exec 8>&-

# Converts the open PR of the Issue branch to a draft when it is ready for review, and sets drafted to the time
# GitHub records for the conversion, so a host clock that runs behind GitHub's never makes oe read its own conversion
# as the person's. It never ends the run: each failure is reported, and the Owner starts anyway.
convert_pr_to_draft() {
  local found pr state is_draft node
  mark_ready_enabled || return 0
  found="$(open_pr_head "${repo}" "${branch_prefix}${n}" 2>"${err}")" || {
    echo "oe start: not converting the PR to a draft: $(head -n1 "${err}")" >&2
    return 0
  }
  pr="${found%%$'\t'*}"
  [[ -n "${pr}" ]] || return 0
  state="$(gh api "repos/${repo}/pulls/${pr}" --jq '"\(.draft)\t\(.node_id)"' 2>"${err}")" || {
    echo "oe start: not converting PR #${pr} to a draft, because reading it failed: $(head -n1 "${err}")" >&2
    return 0
  }
  is_draft="${state%%$'\t'*}"
  node="${state#*$'\t'}"
  [[ "${is_draft}" == false ]] || return 0
  # shellcheck disable=SC2016 # $id is a GraphQL variable, not a shell one
  drafted="$(gh api graphql -f query='mutation($id: ID!) { convertPullRequestToDraft(input: {pullRequestId: $id}) { pullRequest { timelineItems(last: 1, itemTypes: [CONVERT_TO_DRAFT_EVENT]) { nodes { ... on ConvertToDraftEvent { createdAt } } } } } }' \
    -f id="${node}" --jq '.data.convertPullRequestToDraft.pullRequest.timelineItems.nodes[0].createdAt // empty' 2>"${err}")" || {
    echo "oe start: converting PR #${pr} to a draft failed: $(head -n1 "${err}")" >&2
    drafted=""
    return 0
  }
  [[ -n "${drafted}" ]] || echo "oe start: converted PR #${pr} to a draft, but GitHub returned no time for it" >&2
}

# Reads the Issue body into body and the earlier marker's conversion time into carried, so that after a conversion
# only the write of the marker can still fail the start.
read_body() {
  body="$(gh api "repos/${repo}/issues/${n}" --jq '.body // ""' 2>"${err}")" ||
    fail "reading the body of Issue #${n} failed: $(head -n1 "${err}")"
  carried="$(jq -nr --arg body "${body}" "${marker_rules}"$'\n''$body | working_marker | .drafted // empty' 2>"${err}")" ||
    fail "reading the working marker of Issue #${n} failed: $(head -n1 "${err}")"
}

# Writes the working marker of this start at the end of the body read_body read, with the SHA $1 for a Verifier.
# Every earlier marker line is dropped, and every other line of the body stays as it was.
# It sets at, the start time, for the oe end command. The conversion time is drafted when this start converted the PR,
# and otherwise the earlier marker's. A write that fails after a conversion leaves the PR a draft with no time in any
# marker, so a later start reads it as the person's draft and leaves it for the person to mark ready.
write_marker() {
  local session marker updated
  at="$(jq -nr --argjson t "${now}" '$t | todate')" || fail "cannot format the start time"
  session="$(harness_session_id)"
  drafted="${drafted:-${carried}}"
  marker="<!-- oe:working role=${role} at=${at}${1:+ sha=$1}${session:+ session=${session}}${drafted:+ drafted=${drafted}} start=${start_id} -->"
  updated="$(jq -rn --arg body "${body}" --arg marker "${marker}" '
    ($body | if test("\r\n") then "\r\n" else "\n" end) as $nl
    | [$body | split($nl)[] | select(test("^<!-- oe:working ") | not)] | join($nl) | sub("\\s+$"; "")
    | (if . == "" then "" else . + $nl + $nl end) + $marker')" || fail "composing the marker for Issue #${n} failed"
  gh api -X PATCH "repos/${repo}/issues/${n}" -f body="${updated}" >/dev/null 2>"${err}" ||
    fail "writing the working marker on Issue #${n} failed: $(head -n1 "${err}")"
}

# Writes the prompt into the run record and makes the run log's directory, before the marker, so a start that
# fails here leaves no marker.
prepare_run() {
  # The version log names what is installed as the agent launches, so its reads end before the watcher starts.
  ! declare -F version_read >/dev/null || version_read
  # The prompt starts with the instruction, so no harness reads a leading path as one of its own commands.
  printf '%s\n%s\n%s' 'Read the SKILL.md at the path below and follow it with the brief below as its arguments.' \
    "${skill}" "${brief}" >"${record}/prompt" || fail "cannot write the prompt into ${record}"
  logs="$(log_root)" || fail "cannot find the main checkout"
  mkdir -p "${logs}" || fail "cannot create ${logs}"
  log="${logs}/$(run_log_name "${n}" "${start_id}")"
  : >>"${log}" || fail "cannot write the run log ${log}"
  echo "${start_id}" >"${record}/start" || fail "cannot write the run record ${record}"
  [[ "${harness}" == dsh ]] || return 0
  # A headless run joins no Workspace, so a session left in the profile's shared store would show in the web UI
  # under Ungrouped. Single quotes keep any path YAML text, with a quote in it doubled.
  sessions="${log%.log}.sessions"
  # Inside double quotes bash keeps a backslash in the replacement, so the doubled quote comes from a variable.
  local quote="'" doubled="''"
  printf "%s\n  name: '@deepseek-ai/dsh-session-persistence-jsonl'\n  config:\n    root: '%s'\n" \
    '- id: session-persistence-jsonl' "${sessions//${quote}/${doubled}}" >"${record}/session-store.yml" ||
    fail "cannot write the session store overlay into ${record}"
  mkdir -p "${sessions}" || fail "cannot create the session store ${sessions}"
}

if [[ "${role}" == owner ]]; then
  worktree="$(bash "${dir}/oe" worktree add "${n}" --start-id "${start_id}")" || exit $?
  brief="$(bash "${dir}/oe" brief owner "${repo}" "${n}" "${worktree}" ${reason:+"${reason}"})" || exit $?
  prepare_run
  read_body
  convert_pr_to_draft
  write_marker ""
else
  worktree="$(bash "${dir}/oe" worktree add "${n}" --detach --start-id "${start_id}")" || exit $?
  brief="$(bash "${dir}/oe" brief verifier "${repo}" "${n}" "${worktree}")" || exit $?
  prepare_run
  read_body
  write_marker "$(git -C "${worktree}" rev-parse HEAD)"
fi

# setsid puts the watcher in a process session of its own, so a harness that stops the session's process group
# stops neither the watcher nor its agent. Every descriptor past stderr is closed, so a caller that reads oe start's
# output until it ends never waits on the watcher.
unset OE_BOT_ID
if [[ -n "${session_token_set}" ]]; then
  export GH_TOKEN="${session_token}"
else
  unset GH_TOKEN
fi
perl -MPOSIX -e 'POSIX::setsid() >= 0 or die "setsid: $!\n"; exec @ARGV or die "exec: $!\n"' \
  bash "${dir}/oe-watch.sh" "${repo}" "${n}" "${at}" "${start_id}" "${worktree}" "${harness}" "${record}" "${now}" "${role}" \
  </dev/null >>"${log}" 2>&1 3>&- 4>&- 5>&- 6>&- 7>&- 8>&- 9>&- &
# The watcher's process ID goes into the run record before oe start exits, because perl and bash keep it, so a
# second start never finds the record naming only an oe start that has already exited.
watcher=$!
echo "${watcher}" >"${record}/watcher"
# The watcher removes owner from the record once it runs. A watcher that exits before that never started the
# agent, so the start fails instead of reporting an agent that does not run. One that is only slow is left to run.
waited=0
while [[ -e "${record}/owner" ]] && ((waited < start_wait * 10)); do
  kill -0 "${watcher}" 2>/dev/null ||
    fail "the watcher did not start, so no agent runs, and the working marker on Issue #${n} stays live until it expires; ${log} may say why"
  sleep 0.1
  waited=$((waited + 1))
done
label="an Owner"
[[ "${role}" == owner ]] || label="a Verifier"
printf 'Started %s on Issue #%s with start %s; its run log is %s\n' "${label}" "${n}" "${start_id}" "${log}"
