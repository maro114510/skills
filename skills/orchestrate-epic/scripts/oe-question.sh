#!/usr/bin/env bash
# oe question
#
# Writes an Owner's question on its Issue as a question record, or records the person's answer to it as an answer record,
# the person's request to judge the same head again as a re-run request record,
# or a change the person asks for as a request record.
# oe ready then waits on the Issue until the person answers, through this command or with an unmarked comment.
#
# Usage
#
#   oe question <owner/repo> <issue-number> < question
#   oe question <owner/repo> <issue-number> --answer <reply>
#   oe question <owner/repo> <issue-number> --hold <comment-id> [--new-pr <number>] --answer <reply> [<guidance>]
#   oe question <owner/repo> <issue-number> --rerun [<decision>]
#   oe question <owner/repo> <issue-number> --request <change>
#
# Asking
#
# - The question is read from stdin, and must follow skills/shared/question.md in the reader's language,
#   with a letter on each option, as oe-question.jq checks. Anything else is refused and writes nothing.
# - The reader's language is the one create-pr's lang.sh resolves.
# - The question is written into the format below, after the marker, with the heading and the closing line in the reader's language.
#   The heading says an agent asks, because the comment is posted under the user's account.
#
#   <!-- oe:question -->
#   <!-- start=<start ID> -->
#   ### Question from the orchestrate-epic agent working on this Issue
#
#   <question>
#
#   ---
#   Answer in the orchestrate-epic session's conversation, or with a comment on this Issue, ...
#
# - The start ID is the one of the working marker in the Issue body, so a person traces the question to that start's run log.
#   A question written under no marker, under one without a start ID, or when the Issue body cannot be read, has no such line.
#
# Session records
#
# - An answer, a re-run request, and a request carry, on a hidden line after their marker, the ID of the session that ran this command and its harness,
#   read as oe start reads them for the working marker, so a person traces the record to that session's log.
#   A field that is unknown is left out, and so is the line when both are.
#
#   <!-- session=<ID> harness=<harness> -->
#
# Answering
#
# - Only the orchestrate-epic session runs --answer, with the reply the person gave in its conversation.
#   An Owner or a Verifier never runs it, because the answer counts as the person's even when the agents' bot writes it.
# - It answers the Issue's latest hold or question record, as oe-records.jq reads records.
#   A hold written before the question format has no options and no Decision line, so its decision is named by the hold's URL.
# - --hold names the hold the person saw, by the number that ends its URL, and is needed for a hold that holds a question.
#   A reply to a hold that is not the one the Issue waits on now writes nothing.
# - A reply that is one option's letter, in either case, records that option with its label. Any other reply is recorded as written.
# - For an option of a hold, oe-hold.jq gives its label and what must be true before it is recorded, such as a branch the person had to delete,
#   and this command reads that on GitHub first. Guidance the person gave beside the letter follows the label on lines of its own.
#   - An option to judge the same revision again is written as a re-run request, below, with the guidance as its decision.
#   - An option to close the Issue or take over the work writes nothing.
#   - --new-pr is the PR that the shown question named in its option to continue on a new PR.
#
#   <!-- oe:answer -->
#   ### Answer to the question, recorded by the orchestrate-epic session
#
#   <question URL>
#
#   <the chosen option, or the reply>
#
# - Before the answer record, it appends the decision to the decisions section of the Issue body, the only part of the Issue the Verifier reads.
#   The section is headed `## Decisions`, or `## 決定事項` in ja, and is added at the body's end with a note saying that
#   each decision takes precedence over the criteria it contradicts, and a later one over an earlier one.
#   Every other line of the body stays as it was, and a decision already in the section is not appended again.
#   An answer given as a comment on the Issue never reaches the section.
#
#   - <the question's Decision line>
#     - <the chosen option, or the reply>
#     - <question URL>
#
# Requesting a re-run
#
# - Only the orchestrate-epic session runs --rerun, when the person asks in its conversation for the PR's head to be judged again.
#   The request is no answer, so oe ready starts a Verifier on the same head instead of an Owner.
# - It is accepted only while the Issue waits on the person, with a hold or a question newer than the latest answer and the latest re-run request,
#   and the Issue branch has an open PR whose head has no success verdict that verified something, or which is a draft.
#   The verdict is the head's latest verify status other than pending that is newer than the latest re-run request, both on GitHub's clock.
#   It verified something unless its status description says nothing was verified, as oe verdict writes it.
# - The optional decision goes into the decisions section as an answer's reply does, under the question's Decision line, or the hold's URL,
#   and a request without one leaves the Issue body unchanged.
#
#   <!-- oe:rerun -->
#   ### Re-run request, recorded by the orchestrate-epic session
#
#   <hold or question URL>
#
#   <the decision, when given>
#
# Requesting a change
#
# - Only the orchestrate-epic session runs --request, with the change the person asked for in its conversation.
#   A change asked for on the PR or in a plain Issue comment never reaches the Verifier, which reads only the Issue body.
# - It is accepted only while the Issue does not wait on the person, because a reply to a wait is an answer,
#   and its working marker is not live, because an agent already working never reads it.
#   The marker is live as oe ready reads it, so an Owner that pushed, a Verifier that gave its verdict, or an agent that ended no longer holds it.
#   A request refused for a live marker is asked again once the agent ends.
# - The change goes into the decisions section as a `Request:` entry, or `依頼:` in ja, before the record, like an answer's decision,
#   and an entry with the same text is not appended again.
#   The Verifier judges each such entry as a criterion.
# - oe ready reads the record as an answer for the repair signals, the repair cap, and the failure verdict's once, and for nothing else:
#   it ends neither a wait nor a working marker.
#
#   <!-- oe:request -->
#   ### Request, recorded by the orchestrate-epic session
#
#   <the change>
#
# Exit codes
#
# | Code | Meaning | Changed on GitHub |
# |---|---|---|
# | 0 | The question, the answer, the re-run request, or the request was written, and its kind and URL printed, separated by a tab | The record, and for an answer, a re-run request, or a request its decision in the Issue body |
# | 1 | A GitHub read or write failed, or the reader's language could not be resolved | Nothing, or only the decision when the record failed after it; a rerun then writes the record alone |
# | 2 | The arguments are invalid, the question breaks the template, or the reply, the decision, or the change is empty or a letter no option has, or guidance comes without a letter | Nothing |
# | 3 | The Issue has no hold or question to answer, or for --rerun, none newer than the latest answer and re-run request, or the Issue does not wait on the hold --hold names | Nothing |
# | 4 | What the chosen option of a hold needs is not true on GitHub, as stderr says, or for a re-run request, the Issue branch has no open PR, or its head has a success verdict that verified something and the PR is ready for review | Nothing |
# | 5 | For --request, the Issue waits on the person, who answers it instead | Nothing |
# | 6 | For --request, the Issue's working marker is live | Nothing |
# | 7 | The chosen option is the person's to carry out on GitHub, as stderr says, and has no record | Nothing |
set -uo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-bot.sh"

usage() {
  echo "$1" >&2
  echo "Usage: oe question <owner/repo> <issue-number> < question" >&2
  echo "       oe question <owner/repo> <issue-number> [--hold <comment-id> [--new-pr <number>]] --answer <reply> [<guidance>]" >&2
  echo "       oe question <owner/repo> <issue-number> --rerun [<decision>]" >&2
  echo "       oe question <owner/repo> <issue-number> --request <change>" >&2
  exit 2
}

fail() {
  echo "oe question: $1" >&2
  exit 1
}

hold_id="" new_pr="" guidance=""
if [[ "${3-}" == --hold ]]; then
  [[ "${4-}" =~ ^[1-9][0-9]*$ ]] || usage "Invalid hold: ${4-}"
  hold_id="$4"
  set -- "$1" "$2" "${@:5}"
  if [[ "${3-}" == --new-pr ]]; then
    [[ "${4-}" =~ ^[1-9][0-9]*$ ]] || usage "Invalid pull request number: ${4-}"
    new_pr="$4"
    set -- "$1" "$2" "${@:5}"
  fi
  [[ ($# -eq 4 || $# -eq 5) && "$3" == --answer ]] || usage "Expected --answer <reply> [<guidance>] after the hold"
  if [[ $# -eq 5 ]]; then
    [[ "$5" =~ [^[:space:]] ]] || usage "The guidance is empty"
    guidance="$5"
    set -- "${@:1:4}"
  fi
fi
[[ $# -eq 2 || ($# -eq 4 && ("$3" == --answer || "$3" == --request)) || (($# -eq 3 || $# -eq 4) && "$3" == --rerun) ]] ||
  usage "Expected <owner/repo> <issue-number> [--answer <reply> | --rerun [<decision>] | --request <change>]"
[[ "$1" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "Invalid repository: $1"
[[ "$2" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Issue number: $2"
repo="$1"
n="$2"
# Read before bot_env mints a token, so a malformed value stops every mode of this command before it acts.
bot_login >/dev/null || usage "Invalid git config skills.bot"
bot_env "${repo}" || fail "cannot act as the Bot on ${repo}"

lang="$(bash "${dir}/../../create-pr/scripts/lang.sh")"
case $? in
0) lang="${lang%% *}" ;;
2) usage "Invalid reader's language" ;;
*) fail "cannot resolve the reader's language" ;;
esac
rules="$(<"${dir}/oe-question.jq")" || fail "cannot read oe-question.jq"
rules="def lang: \"${lang}\";"$'\n'"${rules}"

err="$(mktemp)" || fail "mktemp failed"
trap 'rm -f "${err}"' EXIT

issue_comments() {
  read_issue_comments "${repo}" "${n}" 2>"${err}" ||
    fail "reading the comments of Issue #${n} failed: $(head -n1 "${err}")"
}

# Appends the decision entry the JSON object on stdin gives, with decision, answer, and url, or with request alone, to the decisions section of the Issue body.
# An entry already in that section, as whole lines, is not appended again, so a rerun after the record write failed changes nothing.
# The same text elsewhere in the body, as in an example, is no entry.
add_to_decisions() {
  local entry body updated section note label request
  entry="$(cat)"
  request="$(jq 'has("request")' <<<"${entry}")" || fail "the decision for Issue #${n} is unreadable"
  if [[ "${lang}" == ja ]]; then
    section="決定事項"
    label="依頼"
    if [[ "${request}" == true ]]; then
      note="このIssueの質問にエンジニアが出した決定と、エンジニアが頼んだ変更です。各決定は矛盾する基準より優先し、後の決定は先の決定より優先します。各依頼はそれ自体が基準です。"
    else
      note="このIssueの質問にエンジニアが出した決定です。各決定は矛盾する基準より優先し、後の決定は先の決定より優先します。"
    fi
  else
    section="Decisions"
    label="Request"
    if [[ "${request}" == true ]]; then
      note="Decisions the engineer made on this Issue, and changes the engineer asked for. Each takes precedence over the criteria it contradicts, a later one over an earlier one, and each request is a criterion of its own."
    else
      note="Decisions the engineer made on this Issue's questions. Each takes precedence over the criteria it contradicts, and a later one over an earlier one."
    fi
  fi
  body="$(gh api "repos/${repo}/issues/${n}" --jq '.body // ""' 2>"${err}")" ||
    fail "reading the body of Issue #${n} failed: $(head -n1 "${err}")"
  updated="$(jq -r --arg body "${body}" --arg heading "${section}" --arg note "${note}" --arg label "${label}" \
    "${rules}"$'\n''(if has("request") then request_entry($label; .request) else decision_entry(.decision; .answer; .url) end) as $entry
    | if ("\n" + ($body | section_text($heading) | gsub("\r"; "")) + "\n" | contains("\n" + $entry + "\n")) then empty
      else $body | add_decision($heading; $note; $entry) end' \
    <<<"${entry}" 2>"${err}")" || fail "composing the decision for Issue #${n} failed: $(head -n1 "${err}")"
  if [[ -n "${updated}" ]]; then
    gh api -X PATCH "repos/${repo}/issues/${n}" -f body="${updated}" >/dev/null 2>"${err}" ||
      fail "writing the decision in the body of Issue #${n} failed: $(head -n1 "${err}")"
  fi
}

# Writes the comment body $1 on the Issue and prints the record kind $2 and the comment's URL, separated by a tab.
post() {
  local url
  url="$(gh api -X POST "repos/${repo}/issues/${n}/comments" -f body="$1" --jq '.html_url' 2>"${err}")" ||
    fail "writing the $2 on Issue #${n} failed: $(head -n1 "${err}")"
  printf '%s\t%s\n' "$2" "${url}"
}

# Sets facts to the jq program that oe-facts.jq needs in front of a filter, with the clock $1 when it is given.
load_facts() {
  local bot
  bot="$(bot_def)" || usage "Invalid git config skills.bot"
  facts="${bot}"$'\n'"$(marker_jq_prelude "$@")"$'\n'"$(<"${dir}/oe-records.jq")"$'\n'"$(<"${dir}/oe-marker.jq")"$'\n'"$(<"${dir}/oe-facts.jq")"$'\n'"def verify_context: \"${verify_context}\";"$'\n'"$(<"${dir}/oe-hold.jq")"$'\n' ||
    fail "cannot read oe-records.jq, oe-marker.jq, oe-facts.jq, or oe-hold.jq"
}

# Prints, as one JSON object, whether the Issue waits on the person, from its comments $1 in the shape issue_comments prints:
# wait and decision are the URL and the Decision line of the hold or question it waits on, or null when it waits on none,
# and answered_at and rerun_at are the epoch seconds of the latest answer and of the latest re-run request, or null.
open_wait() {
  jq -c "${facts}${rules}"$'\n''
    . as $c
    | wait_state
    | {wait: (if .wait == null then null else $c[.wait].url end), decision: (if .wait == null then null else $c[.wait].body | decision_line end),
        answered_at, rerun_at}' <<<"$1" 2>"${err}" ||
    fail "the comments of Issue #${n} are unreadable: $(head -n1 "${err}")"
}

# Prints the verify statuses of the commit $1 as the JSON array that latest_verdict in oe-facts.jq reads.
statuses_of() {
  local lines
  lines="$(verify_statuses gh "${repo}" "$1" 2>"${err}")" || return 1
  jq -Rnc '[inputs | select(. != "") | split("\t") | {state: .[0], at: .[1], verified: (.[2] == "true")}]' <<<"${lines}" 2>"${err}"
}

# Reads the reply to a hold that --hold names, or that holds a question, before anything is written.
# It stops the command when the Issue no longer waits on that hold or the chosen option cannot be recorded.
# Otherwise it leaves in chosen the label of the chosen option, or nothing when the reply is in the person's own words,
# and turns an option to judge the same revision again into the --rerun call that records it.
chosen=""
if [[ "${3-}" == --answer ]]; then
  load_facts
  comments="$(issue_comments)" || exit 1
  found="$(jq -c "${facts}"'. as $c | wait_state.wait as $w | (map(select(record("question") or record("hold"))) | last) as $latest
    | {url: (if $w == null then null else $c[$w].url end), hold: ($latest // {} | if record("hold") then .body | hold_record else null end)}' \
    <<<"${comments}" 2>"${err}")" || fail "the comments of Issue #${n} are unreadable: $(head -n1 "${err}")"
  url="$(jq -r '.url // empty' <<<"${found}")"
  hold="$(jq -c .hold <<<"${found}")"
  if [[ -n "${hold_id}" && "${url##*#issuecomment-}" != "${hold_id}" ]]; then
    echo "oe question: Issue #${n} no longer waits on that hold, so nothing was written; $([[ -n "${url}" ]] && echo "it waits on ${url}" || echo "it waits on nothing")" >&2
    exit 3
  fi
  if [[ -z "${hold_id}" && "${hold}" != null ]]; then
    echo "oe question: the reply does not name the hold it answers, so nothing was written; run the command oe ready prints for Issue #${n}" >&2
    exit 3
  fi
  letter="$(tr -d '[:space:]' <<<"$4" | tr '[:lower:]' '[:upper:]')"
  [[ "${letter}" =~ ^[A-D]$ ]] || letter=""
  [[ -z "${guidance}" || (-n "${letter}" && "${hold}" != null) ]] || usage "Guidance goes with an option's letter of a hold"
  if [[ -n "${letter}" && "${hold}" != null ]]; then
    option="$(jq -nc --argjson hold "${hold}" --arg letter "${letter}" --arg new_pr "${new_pr}" "${facts}"'
      hold_table.causes[$hold.cause].options[$letter]
      | if . != null and (($hold.letters | index($letter)) != null or (.need == "new-pr" and $new_pr != "")) then
          {need, label: option_label($hold.cause; $letter; $hold.lang; $new_pr), effect: .[$hold.lang][1]} else null end' 2>"${err}")" ||
      fail "the hold of Issue #${n} is unreadable: $(head -n1 "${err}")"
    [[ "${option}" != null ]] || usage "The hold has no option ${letter}"
    need="$(jq -r .need <<<"${option}")"
    if [[ "${need}" == person ]]; then
      echo "oe question: this choice has no record, so nothing was written, and the hold stays open until the person acts: $(jq -r .effect <<<"${option}")" >&2
      exit 7
    fi
    if [[ "${need}" != answer ]]; then
      issue_query="$(<"${dir}/oe-ready-issue.graphql")" || fail "cannot read oe-ready-issue.graphql"
      # The Issue read is on stdin and the comments are on a descriptor, since either can exceed the limit of one argument.
      refusal="$(gh_read api graphql -f query="${issue_query}" -F owner="${repo%/*}" -F repo="${repo#*/}" -F num="${n}" \
        -f branch="${branch_prefix}${n}" -f ref="refs/heads/${branch_prefix}${n}" 2>"${err}")" ||
        fail "Issue #${n} read failed: $(head -n1 "${err}")"
      refusal="$(jq -r --slurpfile comments <(printf '%s' "${comments}") --argjson hold "${hold}" --arg letter "${letter}" --arg new_pr "${new_pr}" \
        "${facts}"'.data.repository | (.issue.blockedBy.nodes // error("dependencies unreadable")) as $dependencies
        | issue_pulls($comments[0]) + {$dependencies} | . as $f | option_refusal($hold; $letter; $new_pr; $f) // ""' <<<"${refusal}" 2>"${err}")" ||
        fail "Issue #${n} read failed: $(head -n1 "${err}")"
      if [[ -n "${refusal}" ]]; then
        echo "oe question: option ${letter} cannot be recorded now, so nothing was written: ${refusal}" >&2
        exit 4
      fi
    fi
    chosen="$(jq -r .label <<<"${option}")"
    if [[ "${need}" == rerun* ]]; then
      set -- "$1" "$2" --rerun ${guidance:+"${guidance}"}
    fi
  fi
fi

if [[ "${3-}" == --rerun ]]; then
  decision="${4-}"
  [[ $# -eq 3 || "${decision}" =~ [^[:space:]] ]] || usage "The decision is empty"
  load_facts
  comments="$(issue_comments)" || exit 1
  open="$(open_wait "${comments}")" || exit 1
  url="$(jq -r '.wait // empty' <<<"${open}")"
  if [[ -z "${url}" ]]; then
    echo "oe question: Issue #${n} does not wait on the person, so no re-run request was written" >&2
    exit 3
  fi
  found="$(open_pr_head "${repo}" "${branch_prefix}${n}" 2>"${err}")" || fail "$(head -n1 "${err}")"
  if [[ -z "${found}" ]]; then
    echo "oe question: Issue #${n} has no open PR, so no re-run request was written" >&2
    exit 4
  fi
  pr="${found%%$'\t'*}"
  sha="${found#*$'\t'}"
  if ! statuses="$(statuses_of "${sha}")" ||
    ! verdict="$(jq -r --argjson open "${open}" "${facts}"'latest_verdict($open.rerun_at)
      | if . == null then "none" elif .verified then "verified" else .state end' <<<"${statuses}" 2>"${err}")"; then
    fail "status read for ${sha} failed: $(head -n1 "${err}")"
  fi
  if [[ "${verdict}" == verified ]]; then
    draft="$(gh api "repos/${repo}/pulls/${pr}" --jq '.draft' 2>"${err}")" || fail "pull request read for #${pr} failed: $(head -n1 "${err}")"
    if [[ "${draft}" != true ]]; then
      echo "oe question: the PR head of Issue #${n} has a success verdict that verified something and the PR is ready for review, so no re-run request was written" >&2
      exit 4
    fi
  fi
  if [[ "${lang}" == ja ]]; then
    heading="### orchestrate-epicのセッションが記録した再判定の依頼"
    closing="この依頼はセッションの会話で人が出したものです。次の検証エージェントが同じheadを判定し直します。"
  else
    heading="### Re-run request, recorded by the orchestrate-epic session"
    closing="The person asked for this in the session's conversation. The next Verifier judges the same head again."
  fi
  record="$(record_marker rerun)$(session_line)
${heading}

${url}
"
  if [[ $# -eq 4 ]]; then
    # The decision goes into the body before the record, so the Verifier the request starts reads it.
    jq -c --arg answer "${decision}" '{decision, answer: $answer, url: .wait}' <<<"${open}" | add_to_decisions || exit 1
    record+="
${decision}
"
  fi
  post "${record}
---
${closing}" rerun
  exit 0
fi

if [[ "${3-}" == --request ]]; then
  change="${4-}"
  [[ "${change}" =~ [^[:space:]] ]] || usage "The request is empty"
  load_facts
  comments="$(issue_comments)" || exit 1
  open="$(open_wait "${comments}")" || exit 1
  url="$(jq -r '.wait // empty' <<<"${open}")"
  if [[ -n "${url}" ]]; then
    echo "oe question: Issue #${n} waits on the person at ${url}, so no request was written; answer it instead" >&2
    exit 5
  fi
  now="$(oe_now)" || usage "OE_NOW must be epoch seconds"
  load_facts "${now}"
  body="$(gh api "repos/${repo}/issues/${n}" --jq '.body // ""' 2>"${err}")" ||
    fail "reading the body of Issue #${n} failed: $(head -n1 "${err}")"
  working="$(jq -nc --arg body "${body}" "${facts}"'$body | working_marker' 2>"${err}")" ||
    fail "the working marker of Issue #${n} is unreadable: $(head -n1 "${err}")"
  pushed=null
  statuses='[]'
  # Only the reads that marker_result needs for the marker's role are made.
  case "$(jq -r '.role // empty' <<<"${working}")" in
  owner)
    found="$(open_pr_head "${repo}" "${branch_prefix}${n}" 2>"${err}")" || fail "$(head -n1 "${err}")"
    if [[ -n "${found}" ]]; then
      sha="${found#*$'\t'}"
      pushed="$(pushed_at gh "${repo}" "${branch_prefix}${n}" "${sha}" 2>"${err}")" ||
        fail "activity read for ${branch_prefix}${n} failed: $(head -n1 "${err}")"
      if [[ -z "${pushed}" ]]; then
        if ! committed_at="$(gh api "repos/${repo}/commits/${sha}" --jq '.commit.committer.date' 2>"${err}")" ||
          ! pushed="$(jq -n --arg committed_at "${committed_at}" "${facts}"'push_time(null; $committed_at)' 2>"${err}")"; then
          fail "commit read for ${sha} failed: $(head -n1 "${err}")"
        fi
      fi
    fi
    ;;
  verifier)
    statuses="$(statuses_of "$(jq -r .sha <<<"${working}")")" ||
      fail "status read for the marker's SHA failed: $(head -n1 "${err}")"
    ;;
  *) ;;
  esac
  live="$(jq -nr --argjson marker "${working}" --argjson comments "${comments}" --argjson open "${open}" \
    --argjson pushed "${pushed}" --argjson statuses "${statuses}" "${facts}"'
    if $marker == null then empty else
      marker_result($marker; $comments; $pushed; $statuses; $open.rerun_at) as $result
      | working_state($marker; $comments; $result; $open.answered_at; $open.rerun_at)
      | select(.state == "live") | "\(.role) started at \(.at)"
    end' 2>"${err}")" || fail "the working marker of Issue #${n} is unreadable: $(head -n1 "${err}")"
  if [[ -n "${live}" ]]; then
    echo "oe question: the working marker of Issue #${n} is live (${live}), so no request was written; ask again once it is no longer live" >&2
    exit 6
  fi
  if [[ "${lang}" == ja ]]; then
    heading="### orchestrate-epicのセッションが記録した変更の依頼"
    closing="この依頼はセッションの会話で人が出したものです。次のエージェントが読んで、PRを直します。"
  else
    heading="### Request, recorded by the orchestrate-epic session"
    closing="The person asked for this in the session's conversation. The next agent reads it and repairs the PR."
  fi
  # The request goes into the body before the record, so the Verifier sees it whenever the next Owner starts.
  # A rerun after the record write failed finds its entry already there and appends nothing.
  jq -nc --arg request "${change}" '{request: $request}' | add_to_decisions || exit 1
  post "$(record_marker request)$(session_line)
${heading}

${change}

---
${closing}" request
  exit 0
fi

if [[ $# -eq 4 ]]; then
  reply="$4"
  [[ "${reply}" =~ [^[:space:]] ]] || usage "The reply is empty"
  question="$(jq -c "${facts}${rules}"$'\n''
    map(select(record("question") or record("hold"))) | last
    | if . == null then null else {url, options: (.body | options), decision: (.body | decision_line)} end' <<<"${comments}" 2>"${err}")" ||
    fail "the comments of Issue #${n} are unreadable: $(head -n1 "${err}")"
  if [[ "${question}" == null ]]; then
    echo "oe question: Issue #${n} has no hold or question to answer" >&2
    exit 3
  fi
  trimmed="${reply#"${reply%%[![:space:]]*}"}"
  trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
  answer="${reply}"
  decided="${trimmed}"
  if [[ -n "${chosen}" ]]; then
    answer="${chosen}${guidance:+$'\n'${guidance}}"
    decided="${answer}"
  elif [[ "${trimmed}" =~ ^[A-Da-d]$ ]]; then
    letter="$(tr '[:lower:]' '[:upper:]' <<<"${trimmed}")"
    answer="$(jq -r --arg letter "${letter}" '.options[] | select(.letter == $letter) | "\(.letter). \(.label)"' <<<"${question}")"
    [[ -n "${answer}" ]] || usage "The question has no option ${letter}"
    decided="${answer}"
  fi
  url="$(jq -r .url <<<"${question}")"
  if [[ "${lang}" == ja ]]; then
    heading="### orchestrate-epicのセッションが記録した質問への回答"
    closing="この回答はセッションの会話で人が出したものです。次のエージェントが読んで作業を再開します。"
  else
    heading="### Answer to the question, recorded by the orchestrate-epic session"
    closing="The person gave this answer in the session's conversation. The next agent reads it and resumes the work."
  fi
  # The decision goes into the body before the answer record, so the Verifier sees it whenever the next Owner starts.
  # A rerun after the answer write failed finds its decision already there and appends nothing.
  jq -c --arg answer "${decided}" '{decision, answer: $answer, url}' <<<"${question}" | add_to_decisions || exit 1
  post "$(record_marker answer)$(session_line)
${heading}

${url}

${answer}

---
${closing}" answer
  exit 0
fi

question="$(cat)" || usage "Cannot read the question from stdin"
[[ "${question}" =~ [^[:space:]] ]] || usage "The question on stdin is empty"
problems="$(jq -Rsr "${rules}"$'\n''problems' <<<"${question}" 2>"${err}")" ||
  fail "checking the question failed: $(head -n1 "${err}")"
if [[ -n "${problems}" ]]; then
  {
    echo "oe question: the question does not follow skills/shared/question.md, so nothing was written:"
    while IFS= read -r problem; do
      echo "- ${problem}"
    done <<<"${problems}"
  } >&2
  exit 2
fi

if [[ "${lang}" == ja ]]; then
  heading="### このIssueを担当するorchestrate-epicのエージェントからの質問"
  closing="orchestrate-epicのセッションの会話か、このIssueへのコメントで回答してください。選択肢の記号でも自由な文章でも構いません。次のエージェントが回答を読んで作業を再開します。"
else
  heading="### Question from the orchestrate-epic agent working on this Issue"
  closing="Answer in the orchestrate-epic session's conversation, or with a comment on this Issue, by an option's letter or in your own words. The next agent reads it and resumes the work."
fi
# The start ID names the start this question came from, so a person traces it to that start's run log.
# It only traces the question, so a body or marker that cannot be read leaves it out instead of losing the question.
if ! marker_rules="$(marker_jq_prelude)"$'\n'"$(<"${dir}/oe-records.jq")"$'\n'"$(<"${dir}/oe-marker.jq")" ||
  ! body="$(gh api "repos/${repo}/issues/${n}" --jq '.body // ""' 2>"${err}")" ||
  ! start="$(jq -nr --arg body "${body}" "${marker_rules}"$'\n''$body | working_marker | .id // empty' 2>"${err}")"; then
  start=""
  echo "oe question: cannot read the working marker of Issue #${n}, so the question carries no start ID: $(head -n1 "${err}")" >&2
fi
trace=""
[[ -z "${start}" ]] || trace=$'\n'"<!-- start=${start} -->"
post "$(record_marker question)${trace}
${heading}

${question}

---
${closing}" question
