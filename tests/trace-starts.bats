#!/usr/bin/env bats
# Tests for scripts/trace-starts.sh, which prints what each agent start did and cost with the run version it ran.
# Every source is fixed: version log lines, GitHub answers by path, run logs, and harness transcripts.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  bats_require_minimum_version 1.5.0
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  trace="${BATS_TEST_DIRNAME}/../scripts/trace-starts.sh"
  export HOME="${tmp}/home" GIT_CONFIG_GLOBAL="${tmp}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  unset OE_WORKTREE_ROOT CLAUDE_CONFIG_DIR XDG_DATA_HOME OE_READ_TIMEOUT
  mkdir -p "${HOME}" "${tmp}/bin" "${tmp}/github"
  # Answers a GET from the file named after its path, with / and ? as _, and fails for any other path and any write.
  cat >"${tmp}/bin/gh" <<SH
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"${tmp}/gh-calls"
[[ "\$1" == api && "\$3" == --paginate && "\$4" == --jq && \$# -eq 5 ]] || exit 1
jq -r "\$5" "${tmp}/github/\$(tr '/?' '__' <<<"\$2")" 2>/dev/null
SH
  chmod +x "${tmp}/bin/gh"
  export PATH="${tmp}/bin:${PATH}"
  git init -q "${tmp}/clone"
  logs="${tmp}/clone-oe/.oe-logs"
  mkdir -p "${logs}"
  one=1111111111111111111111111111111111111111
  two=2222222222222222222222222222222222222222
  head=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
  start_a=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  start_c=cccccccccccccccccccccccccccccccc
  prompt="Read the SKILL.md at the path below and follow it with the brief below as its arguments.
/secret/path/SKILL.md
secret brief"
  answer 'repos/o/r/issues/5' '{"created_at": "2027-01-15T06:00:00Z", "closed_at": "2027-01-16T07:30:05Z"}'
  answer 'repos/o/r/issues/5/comments?per_page=100' '[]'
  answer 'repos/o/r/activity?ref=refs/heads/feat/issue-5&per_page=100' '[]'
}

# Saves $2 as GitHub's answer to API path $1.
answer() {
  printf '%s\n' "$2" >"${tmp}/github/$(tr '/?' '__' <<<"$1")"
}

# Appends a version log line for command $1 at time $2 on 2027-01-15, with the fields in jq object $3 over the defaults:
# the first installed commit, matching, run by session s1 under DeepSeek Harness 1.0.
line() {
  jq -nc --arg command "$1" --arg time "2027-01-15T$2Z" --arg one "${one}" "{format: 1, time: \$time, command: \$command,
    status: 0, repo: \"o/r\", session: \"s1\", harness: \"dsh\", harness_version: \"1.0\", commit: \$one, tree: \"matches\",
    instructions: \"i1\", failed: []} + ($3)" >>"${logs}/versions.log"
}

# Appends an oe ready line at time $1 that printed action $2 with reason $3 for Issue 5, with the fields in $4 over the defaults.
printed() {
  line ready "$1" "{epic: 1, lines: [{issue: 5, action: \"$2\", reason: \"$3\"}]} + (${4:-null})"
}

# Appends the oe start and oe end lines of start $1, launched at 07:10 and ended at 08:11, for role $2 and with
# reason $3 as JSON. $4 and $5 are fields over the defaults of each.
start_and_end() {
  line start 07:10:00 "{issue: 5, start: \"$1\", role: \"$2\", reason: $3} + (${4:-null})"
  line end 08:11:00 "{issue: 5, start: \"$1\", ended: \"exit:0\"} + (${5:-null})"
}

# Writes the run log of start $1, whose agent ran from 07:10:05 to 08:10:10 and left a line unfinished.
run_log() {
  printf '%s\n%s\n%s%s\n' "2027-01-15T07:10:05Z oe watch: launching the agent with x in /secret/path as process 1, start $1" \
    "secret agent output" "secret unfinished line" "2027-01-15T08:10:10Z oe watch: the agent exited with status 0" \
    >"${logs}/issue-5-$1.log"
}

# Saves the end record of start $1 for role $2, which began at 07:10 and ended at 08:11, with the SHA $3 for a Verifier.
end_record() {
  answer 'repos/o/r/issues/5/comments?per_page=100' "$(jq -n --arg id "$1" --arg role "$2" --arg sha "${3:-}" '[{
    author_association: "OWNER", user: {login: "me", type: "User"}, html_url: "u", created_at: "2027-01-15T08:11:00Z",
    body: "<!-- oe:end -->\n<!-- start=\($id) -->\n### ended\n\n```text\nrole=\($role)\nstart=\($id)\nat=2027-01-15T07:10:00Z\n\(if $sha == "" then "" else "sha=\($sha)\n" end)ended=exit:0\n```"}]')"
}

# Writes a DeepSeek Harness session named $2 of start $1 from the event lines on stdin.
dsh_session() {
  mkdir -p "${logs}/issue-5-$1.sessions/work/session-$2"
  zstd -q -o "${logs}/issue-5-$1.sessions/work/session-$2/session.v4.jsonl.zstd"
}

# Prints a DeepSeek Harness user message with text $1, and an answer with ID $1, model $2, and tokens $3 to $6.
dsh_user() {
  jq -nc --arg text "$1" '{type: "user/message", data: {content: [{type: "text", text: $text}]}}'
}
dsh_answer() {
  jq -nc --arg id "$1" --arg model "$2" --argjson i "$3" --argjson r "$4" --argjson w "$5" --argjson o "$6" '{type: "assistant/message",
    data: {message: {id: $id, source: {model: $model}, content: [{text: "secret answer"}]},
      usage: {inputTokens: $i, cacheReadTokens: $r, cacheWriteTokens: $w, outputTokens: $o}}}'
}

# Prints the row of start $1 in the output, without its first four columns: the time, the Ticket, the role, and the ID.
row() {
  grep -F "| $1 |" <<<"${output}" | sed 's/.* '"$1"' | //'
}

# Prints the row of Ticket $1 in the Tickets section.
ticket_row() {
  sed -n '/^## Tickets/,/^## Missing/p' <<<"${output}" | grep -F "| $1 |"
}

@test "an Owner's start shows its run version, harness, model, reason class, end, running time, tokens, result, and wait" {
  printed 07:00:00 start-owner "no PR yet"
  printed 07:04:00 start-owner "no PR yet"
  start_and_end "${start_a}" owner '"no PR yet"'
  run_log "${start_a}"
  end_record "${start_a}" owner
  answer 'repos/o/r/activity?ref=refs/heads/feat/issue-5&per_page=100' '[{"activity_type": "push", "timestamp": "2027-01-15T07:40:00Z"}]'
  { dsh_user "${prompt}"; dsh_answer m1 model-a 1 20 300 4000; dsh_answer m2 model-a 2 30 400 5000; } | dsh_session "${start_a}" main
  { dsh_user "secret subtask"; dsh_answer m3 model-b 10 0 0 100; } | dsh_session "${start_a}" sub

  run --separate-stderr bash "${trace}" "${tmp}/clone"

  [ "${status}" -eq 0 ]
  [ "$(grep -F "| ${start_a} |" <<<"${output}" | cut -d'|' -f2-4)" = " 2027-01-15T07:10:00Z | o/r#5 | owner " ]
  [ "$(row "${start_a}")" = "111111111111 | dsh | model-a | no PR yet | exit:0 | 1:00:05 | 13 | 50 | 700 | 9100 | push | 0:10:00 | 111111111111 |" ]
}

@test "a Verifier's start under Claude Code takes its reason from the line that named its head, and counts each answer once" {
  printed 07:05:00 start-verifier "checks passed on ${head}" "{commit: \"${two}\"}"
  start_and_end "${start_a}" verifier null '{harness: "claude"}' '{harness: "claude"}'
  run_log "${start_a}"
  end_record "${start_a}" verifier "${head}"
  answer "repos/o/r/commits/${head}/statuses?per_page=100" '[
    {"context": "oe/verify", "state": "failure", "created_at": "2027-01-15T09:00:00Z"},
    {"context": "oe/verify", "state": "success", "created_at": "2027-01-15T08:09:00Z"},
    {"context": "other", "state": "failure", "created_at": "2027-01-15T08:08:00Z"}]'
  project="${HOME}/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"${tmp}/clone-oe/issue-5")"
  mkdir -p "${project}/own/subagents"
  # An answer is written once per block, and its output grows, so the two lines of m1 are one answer.
  claude_answer() {
    jq -nc --arg id "$1" --argjson o "$2" '{type: "assistant", timestamp: "2027-01-15T07:11:00.5Z", message: {id: $id, model: "model-c",
      usage: {input_tokens: 1, cache_read_input_tokens: 10, cache_creation_input_tokens: 100, output_tokens: $o}}}'
  }
  { jq -nc --arg text "${prompt}" '{type: "user", timestamp: "2027-01-15T07:10:05.9Z", message: {content: $text}}'; claude_answer m1 5; claude_answer m1 1000; } >"${project}/own.jsonl"
  claude_answer m2 2000 >"${project}/own/subagents/agent-1.jsonl"
  # A session a person opened in the same worktree later is not the start's.
  { jq -nc '{type: "user", timestamp: "2027-01-15T09:00:00.0Z", message: {content: "hello"}}'; claude_answer m3 7; } >"${project}/later.jsonl"

  run --separate-stderr bash "${trace}" "${tmp}/clone"

  [ "${status}" -eq 0 ]
  [ "$(row "${start_a}")" = "111111111111 | claude | model-c | checks passed | exit:0 | 1:00:05 | 2 | 20 | 200 | 3000 | success verdict | 0:05:00 | 222222222222 |" ]
}

@test "a start under OpenCode takes its model and tokens from the sessions of its worktree and time in the database" {
  start_and_end "${start_a}" owner '"no PR yet"' '{harness: "opencode"}' '{harness: "opencode"}'
  run_log "${start_a}"
  end_record "${start_a}" owner
  mkdir -p "${HOME}/.local/share/opencode"
  # 2027-01-15 07:10:05 UTC is 1799997005.
  # OpenCode stores a prompt given on its command line in double quotes.
  sqlite3 "${HOME}/.local/share/opencode/opencode.db" "
    create table session_v2 (id text, parent_id text, directory text, time_created integer, tokens_input integer, tokens_output integer,
      tokens_reasoning integer, tokens_cache_read integer, tokens_cache_write integer);
    create table session_message (session_id text, type text, seq integer, data text);
    insert into session_v2 values ('own', null, '${tmp}/clone-oe/issue-5', 1799997006000, 1, 10, 100, 1000, 10000),
      ('sub', 'own', '${tmp}/clone-oe/issue-5', 1799997100000, 2, 20, 200, 2000, 20000),
      ('elsewhere', null, '${tmp}/clone-oe/issue-6', 1799997006000, 7, 7, 7, 7, 7),
      ('earlier', null, '${tmp}/clone-oe/issue-5', 1799990000000, 7, 7, 7, 7, 7);
    insert into session_message values ('own', 'user', 1, json_object('text', '\"${prompt}\"')),
      ('own', 'assistant', 2, '{\"model\": {\"id\": \"model-d\"}}'), ('sub', 'assistant', 1, '{\"model\": {\"id\": \"model-e\"}}');"

  run --separate-stderr bash "${trace}" "${tmp}/clone"

  [ "${status}" -eq 0 ]
  [ "$(row "${start_a}" | cut -d'|' -f2-10)" = " opencode | model-d | no PR yet | exit:0 | 1:00:05 | 3 | 3000 | 30000 | 330 " ]
}

@test "a start that crossed an install, or whose lines name no version, has no run version and says why" {
  while IFS=';' read -r at_start at_end why; do
    : >"${logs}/versions.log"
    start_and_end "${start_a}" owner '"no PR yet"' "${at_start}" "${at_end}"
    run --separate-stderr bash "${trace}" "${tmp}/clone"
    [ "$(row "${start_a}" | cut -d'|' -f1)" = "none: ${why} " ]
  done <<EOF
{};{commit: "${two}"};the lines differ
{};{instructions: "i2"};the lines differ
{tree: "differs"};{};the tree differs
{};{tree: "missing"};a directory of the tree is missing
{tree: "not-compared"};{};a directory could not be compared
{tree: "no-record", commit: null};{};no record entry owns the tree
{tree: "listing-failed", commit: null};{};the listing could not run
EOF
}

@test "a line between the start and its end decides the run version, and one after its first end does not" {
  line start 07:10:00 "{issue: 5, start: \"${start_a}\", role: \"owner\", reason: \"no PR yet\"}"
  line question 07:20:00 "{issue: 5, start: \"${start_a}\", commit: \"${two}\"}"
  line end 08:11:00 "{issue: 5, start: \"${start_a}\", ended: \"exit:0\"}"
  line start 09:10:00 "{issue: 5, start: \"${start_c}\", role: \"owner\", reason: \"no PR yet\"}"
  line end 09:20:00 "{issue: 5, start: \"${start_c}\", ended: \"exit:0\", status: 1}"
  line end 09:21:00 "{issue: 5, start: \"${start_c}\", ended: \"exit:0\", commit: \"${two}\"}"

  run --separate-stderr bash "${trace}" "${tmp}/clone"

  [ "$(row "${start_a}" | cut -d'|' -f1)" = "none: the lines differ " ]
  [ "$(row "${start_c}" | cut -d'|' -f1)" = "111111111111 " ]
}

@test "a start with no oe end line or no oe start line has no run version and is still shown" {
  line start 07:10:00 "{issue: 5, start: \"${start_a}\", role: \"owner\", reason: \"no PR yet\"}"
  line end 09:20:00 "{issue: 5, start: \"${start_c}\", ended: \"limit\"}"

  run --separate-stderr bash "${trace}" "${tmp}/clone"

  [ "$(row "${start_a}" | cut -d'|' -f1,5)" = "none: no oe end line | no end recorded " ]
  [ "$(row "${start_c}" | cut -d'|' -f1,4,5)" = "none: no oe start line | unknown: no oe start line | limit " ]
}

@test "a start that never launched is listed by its status and counts in no measure" {
  line start 07:10:00 "{issue: 5, start: \"${start_a}\", role: \"owner\", reason: \"no PR yet\", status: 3}"
  start_and_end "${start_c}" verifier null '{}' '{ended: "none"}'

  run --separate-stderr bash "${trace}" "${tmp}/clone"

  [ "${status}" -eq 0 ]
  [ "$(row "${start_a}")" = "oe start exited 3 |" ]
  [ "$(row "${start_c}")" = "the agent never started |" ]
  [[ "${output}" == *$'## Agent starts\n\nNo version log that was read holds an agent start.\n'* ]] || false
  [[ "${output}" == *$'## Tickets\n\nNo Ticket has an agent start.\n'* ]] || false
}

@test "the wait counts from the first line after the previous start and after another action, in the same session" {
  printed 06:00:00 start-owner "no PR yet"
  line start 06:10:00 "{issue: 5, start: \"${start_c}\", role: \"owner\", reason: \"no PR yet\"}"
  printed 06:20:00 start-owner "no PR yet"
  printed 06:30:00 wait-answer "question"
  printed 06:40:00 start-owner "an answer since the head's push" '{session: "s2"}'
  printed 07:09:00 start-owner "an answer since the head's push; checks failed on ${head}: test" '{tree: "differs"}'
  start_and_end "${start_a}" owner "\"an answer since the head's push; checks failed on ${head}: test\""

  run --separate-stderr bash "${trace}" "${tmp}/clone"

  [ "$(row "${start_a}" | cut -d'|' -f4,12,13)" = " checks failed + answer | 0:01:00 | none: the tree differs " ]
}

@test "a Ticket shows its starts by role and reason, the sums with how many starts they cover, and its lead time" {
  printed 07:00:00 start-owner "no PR yet"
  start_and_end "${start_a}" owner '"no PR yet"'
  run_log "${start_a}"
  start_and_end "${start_c}" owner '"PR #7 conflicts with its base"'

  run --separate-stderr bash "${trace}" "${tmp}/clone"

  [ "$(ticket_row o/r#5)" = "| o/r#5 | 2 | 0 | owner, conflict: 1; owner, no PR yet: 1 | 1:00:05 over 1 of 2 | 0:10:00 over 1 of 2 | 25:30:05 |" ]

  answer 'repos/o/r/issues/5' '{"created_at": "2027-01-15T06:00:00Z", "closed_at": null}'
  run --separate-stderr bash "${trace}" "${tmp}/clone"
  [ "$(ticket_row o/r#5 | cut -d'|' -f8)" = " still open " ]
}

@test "a missing source is named and says so in its cells, never as zero, and the run exits 1" {
  start_and_end "${start_a}" owner '"no PR yet"'
  rm "${tmp}/github/repos_o_r_issues_5" "${tmp}/github/repos_o_r_issues_5_comments_per_page=100"

  run --separate-stderr bash "${trace}" "${tmp}/clone"

  [ "${status}" -eq 1 ]
  [ "$(row "${start_a}")" = "111111111111 | dsh | no transcript | no PR yet | exit:0 | no run log | no transcript | no transcript | no transcript | no transcript | not read | no line printed it | no line printed it |" ]
  [ "$(ticket_row o/r#5)" = "| o/r#5 | 1 | 0 | owner, no PR yet: 1 | unknown | unknown | not read |" ]
  [ "$(sed -n '/^## Missing sources/,/^## Inputs/p' <<<"${output}" | grep '^- ')" = "- GitHub repos/o/r/issues/5/comments: the read failed
- GitHub repos/o/r/issues/5: the read failed
- run log issue-5-${start_a}.log: there is none
- transcript of start ${start_a}: no transcript" ]
}

@test "a token class that some or all answers do not record says so instead of counting zero" {
  start_and_end "${start_a}" owner '"no PR yet"'
  run_log "${start_a}"
  { dsh_user "${prompt}"; dsh_answer m1 model-a 1 20 null 4000; dsh_answer m2 model-a 2 null null 5000; } |
    jq -c 'del(.data.usage[]? | nulls)' | dsh_session "${start_a}" main

  run --separate-stderr bash "${trace}" "${tmp}/clone"

  [ "$(row "${start_a}" | cut -d'|' -f7-10)" = " 3 | 20 over 1 of 2 answers | not recorded | 9000 " ]
}

@test "a start with an unreadable transcript shows no token sum, because the rest would read as its cost" {
  start_and_end "${start_a}" owner '"no PR yet"'
  run_log "${start_a}"
  { dsh_user "${prompt}"; dsh_answer m1 model-a 1 20 300 4000; } | dsh_session "${start_a}" main
  printf '{"type": "assistant/mess' | dsh_session "${start_a}" sub

  run --separate-stderr bash "${trace}" "${tmp}/clone"

  [ "${status}" -eq 1 ]
  unreadable="a transcript is unreadable"
  [ "$(row "${start_a}" | cut -d'|' -f3,7-10)" = " model-a | ${unreadable} | ${unreadable} | ${unreadable} | ${unreadable} " ]
  [[ "${output}" == *"- transcript session-sub: it is unreadable"* ]] || false
}

@test "a Verifier's start whose judged head is unknown says so instead of claiming that no line printed it" {
  printed 07:05:00 start-verifier "checks passed on ${head}"
  start_and_end "${start_a}" verifier null

  run --separate-stderr bash "${trace}" "${tmp}/clone"

  unknown="unknown: no head in an end record"
  [ "$(row "${start_a}" | cut -d'|' -f4,11-13)" = " ${unknown} | no end record | ${unknown} | ${unknown} " ]
}

@test "a clone with no version log is named as missing, and a clone given twice counts once" {
  git init -q "${tmp}/empty"
  start_and_end "${start_a}" owner '"no PR yet"'

  run --separate-stderr bash "${trace}" "${tmp}/empty" "${tmp}/clone" "${tmp}/clone"

  [ "${status}" -eq 1 ]
  [[ "${output}" == *"- version log of empty-oe: there is none, so no start of this clone is shown"* ]] || false
  [ "$(ticket_row o/r#5 | cut -d'|' -f3)" = " 1 " ]
}

@test "two runs on the same inputs print the same, name the commit and the inputs, and only read GitHub" {
  start_and_end "${start_a}" owner '"no PR yet"'
  run_log "${start_a}"
  end_record "${start_a}" owner
  { dsh_user "${prompt}"; dsh_answer m1 model-a 1 20 300 4000; } | dsh_session "${start_a}" main
  before="$(find "${tmp}/clone" "${tmp}/clone-oe" "${HOME}" -type f -exec git hash-object {} + | sort)"

  run --separate-stderr bash "${trace}" "${tmp}/clone"
  first="${output}"
  run --separate-stderr bash "${trace}" "${tmp}/clone"

  [ "${status}" -eq 0 ]
  [ -z "${stderr}" ]
  [ "${output}" = "${first}" ]
  [[ "${output}" == *"at commit $(git -C "${BATS_TEST_DIRNAME}" rev-parse HEAD)"* ]] || false
  [[ "${output}" == *"| version log of clone-oe | $(git hash-object "${logs}/versions.log") |"* ]] || false
  [[ "${output}" == *"| run log issue-5-${start_a}.log | $(git hash-object "${logs}/issue-5-${start_a}.log") |"* ]] || false
  [[ "${output}" == *"| transcript session-main | "* ]] || false
  # No text of a transcript or a run log and no path of the host is printed.
  [[ "${output}" != *secret* && "${output}" != *"${tmp}"* ]] || false
  [ "$(find "${tmp}/clone" "${tmp}/clone-oe" "${HOME}" -type f -exec git hash-object {} + | sort)" = "${before}" ]
  [ "$(grep -cvE '^api [^ ]+ --paginate --jq ' "${tmp}/gh-calls")" -eq 0 ]
}

@test "no clone, or a directory in no clone, exits 2" {
  run --separate-stderr bash "${trace}"
  [ "${status}" -eq 2 ]
  run --separate-stderr bash "${trace}" "${tmp}"
  [ "${status}" -eq 2 ]
}
