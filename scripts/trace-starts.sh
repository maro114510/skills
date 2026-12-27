#!/usr/bin/env bash
# Prints what each agent start of orchestrate-epic did and cost, with the run version it ran, as Tracing Measures to a
# Run Version in docs/design/development-pipeline.md says. A person runs it, on the host that ran the starts.
# It only reads: it writes nothing to GitHub and nothing on the host but temporary files it removes.
# It judges nothing, and no oe command and no skill runs it.
#
# Usage
#
#   scripts/trace-starts.sh <clone>...
#   make trace-starts CLONES="<clone>..."
#
# - <clone> is the shared checkout oe ran from, or any worktree of it. Its version log is found as oe finds it.
# - It needs gh and jq, zstd for the transcripts of DeepSeek Harness, and sqlite3 for OpenCode's.
#
# Output
#
# Markdown: this script's commit, the agent starts, the starts that launched no agent, the Tickets, the sources that
# are missing, and every input with a hash of what was read, so the same inputs give the same numbers.
# It holds no path of the host and no text of a transcript, a run log, a comment, or a reason. A reason is shown by its class.
# A value whose source is missing says so in its cell and is never shown as zero.
#
# Each agent start
#
# | Column | Read from |
# |---|---|
# | Started | The time of its oe start line, or of its first line when it has none |
# | Role | Its oe start line, or its end record |
# | Run version | The commit on its oe start line when every line with its start ID up to the first oe end line names that commit, a matching tree, and the same instructions, and otherwise why it has none |
# | Harness | The harness on its oe start line |
# | Model | The models that answered in the agent's own session, not in its subagents' |
# | Reason | The class of the reason, below. An Owner's is on its oe start line, and a Verifier's on the latest earlier oe ready or oe wait line of the session that printed start-verifier with the head it judged, which its end record names |
# | Ended | Its first oe end line, or its end record: exit and the status, limit, or signal |
# | Ran | From the launch to the exit of the agent in the run log, as hours:minutes:seconds |
# | Tokens | The sums over the agent's session and its subagents'. Input counts neither cache reads nor cache writes, and output includes reasoning. Each model answer counts once. A class some answers do not record names how many do, and an unreadable transcript leaves no sum |
# | Result | What it left on GitHub between its start and its end record: a Verifier's verdict on the head, and an Owner's push to the Issue branch, question, or both |
# | Printed to started | From the line that first printed the start to its oe start line, as the Design Doc defines that line |
# | Version that printed it | The commit on that line, or why it names none |
#
# - A start whose oe start line has a nonzero exit status, or whose oe end line says none, launched no agent. It is
#   listed apart and counts in no measure.
# - A start whose oe start was killed has no such line, so it has no run version, and its other columns come from the
#   end record.
#
# Each Ticket: its starts by role and by reason, the sums of Ran and Printed to started, and its lead time, from the
# creation of the Issue to its closing. A sum over fewer starts than the Ticket has names both counts. The row names no
# run version, because its starts can have several and the lead time belongs to none.
#
# | Reason class | The reason oe ready gave holds |
# |---|---|
# | no PR yet | no PR yet |
# | conflict | conflicts with its base |
# | checks failed | checks failed on |
# | answer | an answer since the head's push |
# | request | a request since the head's push |
# | changes requested | a trusted Changes requested review |
# | review comment | a trusted review-thread comment |
# | failure verdict | failure verdict on |
# | checks passed | checks passed on |
# | none given, other | No reason, or none of the above |
#
# A reason with several causes has every class it holds, joined by +. The log keeps 200 bytes of a reason, so a cause
# after those is not seen.
#
# | Harness | The start's sessions |
# |---|---|
# | dsh | Every session in the start's own store beside its run log |
# | claude | The sessions in the worktree's project directory that began between the launch and the exit, with their subagents' |
# | opencode | The sessions of the worktree in OpenCode's database that began between the launch and the exit |
#
# The agent's own session is the one whose first message is the prompt oe start built. Without one, the model and the
# tokens have no transcript.
#
# Exit codes
#
# | Code | Meaning |
# |---|---|
# | 0 | Every source was read |
# | 1 | A source is missing or could not be read. Missing sources names it, and the tables show the rest |
# | 2 | The arguments are invalid, or gh or jq is not on PATH |
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scripts="${here}/../skills/orchestrate-epic/scripts"
# shellcheck source-path=SCRIPTDIR source=../skills/orchestrate-epic/scripts/oe-config.sh
source "${scripts}/oe-config.sh"
# shellcheck source-path=SCRIPTDIR source=../skills/orchestrate-epic/scripts/oe-bot.sh
source "${scripts}/oe-bot.sh"

refuse() {
  echo "trace-starts: $1" >&2
  exit 2
}

[[ $# -gt 0 ]] || refuse "usage: scripts/trace-starts.sh <clone>..."
for command in gh jq; do
  command -v "${command}" >/dev/null || refuse "${command} is not on PATH"
done

tmp="$(mktemp -d)" || refuse "mktemp failed"
trap 'rm -rf "${tmp}"' EXIT
for file in lines tickets facts inputs missing logs; do : >"${tmp}/${file}"; done

# Records that source $1 is missing or could not be read. It is a file, because some callers run in a subshell.
missing() {
  printf '%s\n' "$1" >>"${tmp}/missing"
}

# Records that the content of file $2 was read as input $1.
record_input() {
  printf '%s\t%s\n' "$1" "$(git hash-object --no-filters -- "$2")" >>"${tmp}/inputs"
}

# Reads GitHub API path $1 through jq filter $2 into file $3, and records it.
# Fails, leaving the file empty, when the read fails.
github() {
  if gh_read api "$1" --paginate --jq "$2" >"$3" 2>/dev/null; then
    record_input "GitHub $1" "$3"
  else
    : >"$3"
    missing "GitHub $1: the read failed"
    return 1
  fi
}

# Prints the UTC time of the first or last line the watcher wrote into run log $1 that matches $2, as $3 says.
# The agent's output is in the same file and may not end its last line, so the watcher's text can follow it on a line.
watcher_time() {
  LC_ALL=C grep -aoE "[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z oe watch: $2" "$1" | "$3" -n 1 | cut -c1-20
}

# How the prompt of an agent oe start built begins, as prepare_run in oe-start.sh writes it.
prompt_start="Read the SKILL.md at the path below and follow it with the brief below as its arguments."

# Each of the next three prints {model, tokens} for one start, or nothing when no session is the agent's own.
# Its tokens are null when a transcript is unreadable, because the sum of the others would read as the start's cost.

# Names transcript $1 as missing, and prints what sum_answers reads for it.
unreadable() {
  missing "$1: it is unreadable"
  echo '{"unreadable": true, "answers": []}'
}

# $1 is the start's session store.
dsh_usage() {
  local file name
  command -v zstd >/dev/null || {
    missing "DeepSeek Harness transcripts: zstd is not on PATH"
    return 0
  }
  while IFS= read -r file; do
    name="transcript $(basename "$(dirname "${file}")")"
    if ! zstd -dcq -- "${file}" >"${tmp}/raw" 2>/dev/null; then
      unreadable "${name}"
      continue
    fi
    record_input "${name}" "${tmp}/raw"
    jq -nc --arg prompt "${prompt_start}" '
      reduce inputs as $e ({own: null, answers: []};
        if $e.type == "user/message" and .own == null
        then .own = ([$e.data.content[]? | .text? // empty] | first // "" | startswith($prompt))
        elif $e.type == "assistant/message" and $e.data.usage != null
        then .answers += [{id: $e.data.message.id, model: $e.data.message.source.model, input: $e.data.usage.inputTokens,
          cache_read: $e.data.usage.cacheReadTokens, cache_write: $e.data.usage.cacheWriteTokens, output: $e.data.usage.outputTokens}]
        else . end)' "${tmp}/raw" 2>/dev/null || unreadable "${name}"
  done < <(find "$1" -type f -name '*.jsonl.zstd' | LC_ALL=C sort) | sum_answers
}

# $1 is the worktree, and $2 and $3 are the launch and the exit in UTC.
claude_usage() {
  local project file sub name top began
  # Claude Code names a project's directory after its path, with every character but a letter or a digit as a dash.
  project="${CLAUDE_CONFIG_DIR:-${HOME}/.claude}/projects/$(LC_ALL=C sed 's/[^A-Za-z0-9]/-/g' <<<"$1")"
  for file in "${project}"/*.jsonl; do
    [[ -f "${file}" ]] || continue
    began="$(jq -rn 'first(inputs | .timestamp? // empty) | sub("\\.[0-9]+"; "")' "${file}" 2>/dev/null)"
    [[ -n "${began}" && ! "${began}" < "$2" && ! "${began}" > "$3" ]] || continue
    while IFS= read -r sub; do
      name="transcript $(basename "${sub}" .jsonl)"
      top=false
      [[ "${sub}" != "${file}" ]] || top=true
      record_input "${name}" "${sub}"
      jq -nc --arg prompt "${prompt_start}" --argjson top "${top}" '
        reduce inputs as $e ({own: null, answers: []};
          if $e.type == "user" and $e.isMeta != true and .own == null
          then .own = ($top and ($e.message.content
            | if type == "string" then . else [.[]? | .text? // empty] | first // "" end | startswith($prompt)))
          elif $e.type == "assistant" and $e.message.usage != null and $e.message.model != "<synthetic>"
          then .answers += [{id: $e.message.id, model: $e.message.model, input: $e.message.usage.input_tokens,
            cache_read: $e.message.usage.cache_read_input_tokens, cache_write: $e.message.usage.cache_creation_input_tokens,
            output: $e.message.usage.output_tokens}]
          else . end)' "${sub}" 2>/dev/null || unreadable "${name}"
    done < <(
      printf '%s\n' "${file}"
      [[ ! -d "${file%.jsonl}/subagents" ]] || find "${file%.jsonl}/subagents" -type f -name '*.jsonl' | LC_ALL=C sort
    )
  done | sum_answers
}

# $1 is the worktree, $2 and $3 are the launch and the exit in UTC, and $4 is the start ID.
opencode_usage() {
  local db="${XDG_DATA_HOME:-${HOME}/.local/share}/opencode/opencode.db" quote="'" doubled="''" dir
  # Bash 3.2 keeps a backslash in the replacement inside double quotes, so the quotes come from variables.
  dir="${1//${quote}/${doubled}}"
  [[ -f "${db}" ]] || return 0
  # Only whether a session's first message is the prompt oe start built leaves the database, never its text.
  # OpenCode stores a prompt given on its command line in double quotes.
  if ! sqlite3 -readonly -json "${db}" "
    select s.id, s.tokens_input as input, s.tokens_cache_read as cache_read, s.tokens_cache_write as cache_write,
      s.tokens_output + s.tokens_reasoning as output,
      s.parent_id is null and coalesce((select substr(ltrim(json_extract(m.data, '\$.text'), '\"'), 1, ${#prompt_start}) = '${prompt_start}'
        from session_message m where m.session_id = s.id and m.type = 'user' order by m.seq limit 1), 0) as own,
      (select group_concat(model, ', ') from (select distinct json_extract(m.data, '\$.model.id') as model
        from session_message m where m.session_id = s.id and m.type = 'assistant' order by model)) as model
    from session_v2 s
    where s.directory = '${dir}' and s.time_created / 1000 between unixepoch('$2') and unixepoch('$3')
    order by s.id" >"${tmp}/raw" 2>/dev/null; then
    missing "OpenCode's sessions of start $4: the database cannot be read"
    return 0
  fi
  [[ -s "${tmp}/raw" ]] || return 0
  record_input "OpenCode's sessions of start $4" "${tmp}/raw"
  jq -c '.[] | {own: (.own == 1), answers: [select(.model != null) | {id, model, input, cache_read, cache_write, output}]}' "${tmp}/raw" | sum_answers
}

# Sums the answers of every session on stdin, one object per session. One answer can be on several lines of a
# transcript, growing as it streams, and in several sessions when one continues another, so each counts once, at its largest.
sum_answers() {
  jq -sc '[.[].answers[]] as $answers
    | any(.[]; .unreadable) as $unreadable
    | if $unreadable or (any(.[]; .own == true) and ($answers | length) > 0) then
      {model: ([.[] | select(.own == true) | .answers[].model | values] | unique | join(", ") | if . == "" then null else . end),
        tokens: (if $unreadable then null else $answers | to_entries | group_by(.value.id // .key) | map(map(.value) | max_by(.output // 0))
          | . as $all | reduce ("input", "cache_read", "cache_write", "output") as $class ({};
              .[$class] = ($all | map(.[$class] | values) | {sum: add, known: length, of: ($all | length)})) end)}
    else empty end'
}

# Appends what start $3 of Issue $2 in repository $1 left outside the version log, as one fact of trace-starts.jq.
# $4 is its harness, $5 the clone's worktree root, $6 the run log directory, and $7 whether it wrote a question.
start_facts() {
  local repo="$1" n="$2" id="$3" harness="$4" root="$5" logs="$6" question="$7"
  local log record launched="" exited="" ran_why="" usage="" usage_why="no transcript" role sha at end result verdict pushes
  log="${logs}/$(run_log_name "${n}" "${id}")"
  if [[ -f "${log}" ]]; then
    record_input "run log ${log##*/}" "${log}"
    launched="$(watcher_time "${log}" "launching the agent with .* start ${id}" head)"
    exited="$(watcher_time "${log}" "the agent exited with status [0-9]+" tail)"
    [[ -n "${exited}" ]] || ran_why="no exit in the run log"
    [[ -n "${launched}" ]] || ran_why="no launch in the run log"
  else
    ran_why="no run log"
    missing "run log ${log##*/}: there is none"
  fi
  case "${harness}" in
  dsh) [[ ! -d "${log%.log}.sessions" ]] || usage="$(dsh_usage "${log%.log}.sessions")" ;;
  claude | opencode)
    # The run log's times pick the start's sessions among those of the same worktree.
    if [[ -n "${ran_why}" ]]; then
      usage_why="${ran_why}"
    elif [[ "${harness}" == claude ]]; then
      usage="$(claude_usage "${root}/issue-${n}" "${launched}" "${exited}")"
    else
      usage="$(opencode_usage "${root}/issue-${n}" "${launched}" "${exited}" "${id}")"
    fi
    ;;
  *) usage_why="unknown harness" ;;
  esac
  if [[ -z "${usage}" ]]; then
    missing "transcript of start ${id}: ${usage_why}"
  elif jq -e '.tokens == null' <<<"${usage}" >/dev/null; then
    usage_why="a transcript is unreadable"
  fi
  # The first record by a trusted author that opens with this start ID, as oe ready reads it, and the fields it folds.
  record="$(jq -c --arg id "${id}" "${record_rules}"'
    (marker("end") + "\n<!-- start=\($id) -->") as $head
    | [.[] | select(record("end") and ((.body // "") | . == $head or startswith($head + "\n")))] | min_by(.createdAt)
    | if . == null then {} else
        ([.body | split("\n")[] | capture("^(?<key>role|at|sha|ended)=(?<value>\\S+)")] | from_entries) + {end: .createdAt} end' \
    "${tmp}/comments")" || record="{}"
  IFS=$'\t' read -r role sha at end < <(jq -r '[.role, .sha, .at, .end] | map(. // "-") | @tsv' <<<"${record}")
  # What appeared between the start and its end record is this start's, because one start per Issue runs at a time.
  if [[ "${comments_read}" == false ]]; then
    result="not read"
  elif [[ "${end}" == - ]]; then
    result="no end record"
  elif [[ "${role}" == verifier && "${sha}" != - ]]; then
    if github "repos/${repo}/commits/${sha}/statuses?per_page=100" \
      ".[] | select(.context == \"${verify_context:?}\" and .state != \"pending\") | \"\\(.created_at)\\t\\(.state)\"" "${tmp}/statuses"; then
      verdict="$(awk -F '\t' -v from="${at}" -v to="${end}" '$1 >= from && $1 <= to { print $2; exit }' "${tmp}/statuses")"
      result="${verdict:-no} verdict"
    else
      result="not read"
    fi
  elif [[ "${role}" == owner ]]; then
    if [[ "${pushes_read}" == true ]]; then
      pushes="$(awk -v from="${at}" -v to="${end}" '$1 >= from && $1 <= to' "${tmp}/pushes")"
      result="no push"
      [[ -z "${pushes}" ]] || result="push"
    else
      result="pushes not read"
    fi
    [[ "${question}" != true ]] || result+=", question"
  else
    result="no fields in the end record"
  fi
  jq -nc --arg start "${id}" --arg launched "${launched}" --arg exited "${exited}" --arg ran_why "${ran_why}" \
    --arg result "${result}" --arg usage_why "${usage_why}" --argjson record "${record}" --argjson usage "${usage:-null}" '
    {start: $start, role: $record.role, sha: $record.sha, ended: $record.ended, model: $usage.model,
      tokens: $usage.tokens, tokens_why: $usage_why, result: $result, ran_why: $ran_why,
      ran: (if $ran_why != "" then null else ($exited | fromdateiso8601) - ($launched | fromdateiso8601) end)}' >>"${tmp}/facts"
}

for clone in "$@"; do
  logs="$(cd "${clone}" 2>/dev/null && log_root)" || refuse "${clone} is not in a clone"
  # Two worktrees of one clone share a log, which counts once.
  ! grep -qxF -- "${logs}" "${tmp}/logs" || continue
  printf '%s\n' "${logs}" >>"${tmp}/logs"
  bot="$(cd "${clone}" && bot_def)" || refuse "${clone} has an invalid git config skills.bot"
  record_rules="${bot}"$'\n'"$(<"${scripts}/oe-records.jq")"$'\n'
  # The worktree root is named after the clone, so its name tells the clone without a path.
  name="version log of $(basename "$(dirname "${logs}")")"
  # A running oe can append while this reads, so every step works on one copy.
  if ! cp "${logs}/versions.log" "${tmp}/log" 2>/dev/null; then
    missing "${name}: there is none, so no start of this clone is shown"
    continue
  fi
  record_input "${name}" "${tmp}/log"
  jq -cR 'fromjson? | objects | select(.format == 1)' "${tmp}/log" >"${tmp}/own"
  skipped=$(($(grep -c '' "${tmp}/log") - $(grep -c '' "${tmp}/own")))
  ((skipped == 0)) || missing "${name}: ${skipped} lines are not in format 1"
  cat "${tmp}/own" >>"${tmp}/lines"
  # A finished start's worktree is gone, so its root is resolved instead, because the harnesses name a worktree by its real path.
  root="$(cd "${logs}/.." && pwd -P)"

  while IFS=$'\t' read -r repo n <&3; do
    if github "repos/${repo}/issues/${n}" '{created: .created_at, closed: .closed_at}' "${tmp}/issue"; then
      jq -c --arg repo "${repo}" --argjson n "${n}" '. + {repo: $repo, issue: $n}' "${tmp}/issue" >>"${tmp}/tickets"
    fi
    comments_read=true
    if read_issue_comments "${repo}" "${n}" >"${tmp}/comments" 2>/dev/null; then
      record_input "GitHub repos/${repo}/issues/${n}/comments" "${tmp}/comments"
    else
      echo '[]' >"${tmp}/comments"
      comments_read=false
      missing "GitHub repos/${repo}/issues/${n}/comments: the read failed"
    fi
    pushes_read=true
    github "repos/${repo}/activity?ref=refs/heads/${branch_prefix:?}${n}&per_page=100" \
      '.[] | select(.activity_type != "branch_deletion") | .timestamp | sub("\\.[0-9]+"; "")' "${tmp}/pushes" || pushes_read=false
    while IFS=$'\t' read -r id harness question <&4; do
      start_facts "${repo}" "${n}" "${id}" "${harness}" "${root}" "${logs}" "${question}"
    done 4< <(jq -sr --arg repo "${repo}" --argjson n "${n}" '
      [.[] | select(.start != null and .repo == $repo and .issue == $n)] | group_by(.start)[]
      # A start that launched no agent has no run log, transcript, or result to look for.
      | select(any(.[]; (.command == "start" and .status != 0) or (.command == "end" and .ended == "none")) | not)
      | [.[0].start, ([.[] | select(.command == "start" or .command == "end") | .harness | values] | first // "-"),
        any(.[]; .command == "question" and .status == 0)] | @tsv' "${tmp}/own")
  done 3< <(jq -sr '[.[] | select(.start != null and .repo != null and .issue != null) | [.repo, .issue]] | unique[] | @tsv' "${tmp}/own")
done

commit="$(git -C "${here}" rev-parse HEAD 2>/dev/null)" || commit="unknown"
[[ -z "$(git -C "${here}/.." status --porcelain -- scripts skills/orchestrate-epic/scripts 2>/dev/null)" ]] || commit+=" with uncommitted changes"
printf '# Agent starts by run version\n\nComputed by scripts/trace-starts.sh at commit %s.\n\n' "${commit}"
jq -nr --slurpfile lines "${tmp}/lines" --slurpfile tickets "${tmp}/tickets" --slurpfile facts "${tmp}/facts" -f "${here}/trace-starts.jq" || {
  echo "trace-starts: the measures could not be computed" >&2
  exit 1
}
printf '## Missing sources\n\n'
if [[ -s "${tmp}/missing" ]]; then LC_ALL=C sort -u "${tmp}/missing" | sed 's/^/- /'; else echo "None."; fi
printf '\n## Inputs\n\n'
if [[ -s "${tmp}/inputs" ]]; then
  printf '| Read | Hash of what was read |\n|---|---|\n'
  LC_ALL=C sort -u "${tmp}/inputs" | awk -F '\t' '{ gsub(/\|/, " ", $1); printf "| %s | %s |\n", $1, $2 }'
else
  echo "None."
fi
[[ ! -s "${tmp}/missing" ]]
