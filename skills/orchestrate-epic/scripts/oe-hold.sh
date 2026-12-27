#!/usr/bin/env bash
# oe hold
#
# Records that an Issue waits on the person, as one Issue comment that asks what to decide, with lettered options, and gives the reason oe ready gave.
# oe ready then gives the Issue wait-answer until the session records the person's answer with oe question --answer.
#
# Usage
#
#   oe hold <owner/repo> <issue-number> --cause <cause> --options <letters> [<fact>] <reason>
#   oe hold <owner/repo> <issue-number> <reason>
#
# - oe-hold.jq holds each cause, with its question and its options by letter, and the fact it keeps. A fact is one of these:
#   --merged-pr <number>, which pr-merged needs, --closed-pr <number>, --head <sha>, or --dependencies <number>[,<number>...].
# - Without --cause the comment holds the reason alone, and the person answers in their own words.
# - oe ready prints this command, filled in, as the fourth field of each hold line.
# - Only the orchestrate-epic session runs it. The session also shows the question in its conversation, because the comment is the record of the wait, never its only notice.
# - The comment is written in the language create-pr's lang.sh resolves:
#
#   <!-- oe:hold -->
#   <!-- session=<ID> harness=<harness> -->
#   <!-- cause=<cause> <fact>=<value> -->
#   <!-- pr=<number> -->
#   ### The orchestrate-epic session holds this Issue for the person
#
#   <the question, or the reason alone>
#
#   ---
#   Answer in the orchestrate-epic session's conversation, ...
#
# - The first hidden line names the session that ran this command and its harness, read as oe start reads them for the working marker,
#   so a person traces the hold to that session's log. A field that is unknown is left out, and so is the line when both are.
# - The cause line keeps what oe question needs to check the option the person chooses, and is left out without --cause.
# - The pr line names the PR of --merged-pr, and no reason ever adds it, so oe ready releases the merged PR only for an answer to this hold, and not for an answer to another hold or question.
#
# Exit codes
#
# | Code | Meaning | Changed on GitHub |
# |---|---|---|
# | 0 | The hold was written, and hold and the comment's URL printed, separated by a tab | One Issue comment |
# | 1 | A GitHub write failed, or the reader's language could not be resolved | Nothing |
# | 2 | The arguments are invalid, such as a cause or an option oe-hold.jq does not hold, or the reason is empty | Nothing |
set -uo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-bot.sh"

usage() {
  echo "$1" >&2
  echo "Usage: oe hold <owner/repo> <issue-number> --cause <cause> --options <letters> [--merged-pr <n> | --closed-pr <n> | --head <sha> | --dependencies <n,...>] <reason>" >&2
  echo "       oe hold <owner/repo> <issue-number> <reason>" >&2
  exit 2
}

fail() {
  echo "oe hold: $1" >&2
  exit 1
}

[[ $# -ge 3 ]] || usage "Expected <owner/repo> <issue-number> <reason>"
[[ "$1" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "Invalid repository: $1"
[[ "$2" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Issue number: $2"
repo="$1"
n="$2"
shift 2
cause="" options="" fact="" value=""
while [[ $# -gt 1 ]]; do
  case "$1" in
  --cause) cause="$2" ;;
  --options) options="$2" ;;
  --merged-pr | --closed-pr | --head | --dependencies)
    [[ -z "${fact}" ]] || usage "Expected at most one fact"
    fact="$1" value="$2"
    ;;
  *) usage "Unknown argument: $1" ;;
  esac
  shift 2
done
[[ $# -eq 1 ]] || usage "Expected a reason as the last argument"
reason="$1"
[[ "${reason}" =~ [^[:space:]] ]] || usage "The reason is empty"
case "${fact}" in
"") ;;
--merged-pr | --closed-pr) [[ "${value}" =~ ^[1-9][0-9]*$ ]] || usage "Invalid pull request number: ${value}" ;;
--head) [[ "${value}" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || usage "Invalid SHA: ${value}" ;;
*) [[ "${value}" =~ ^[1-9][0-9]*(,[1-9][0-9]*)*$ ]] || usage "Invalid dependencies: ${value}" ;;
esac
case "${fact}" in
--merged-pr) fact='pr' ;;
--closed-pr) fact='closed' ;;
*) fact="${fact#--}" ;;
esac
rules="$(<"${dir}/oe-hold.jq")" || fail "cannot read oe-hold.jq"
# The functions of oe-hold.jq that read an Issue need these, and writing a question calls none of them.
rules='def epoch: .; def dropped: .; def verify_context: "";'$'\n'"${rules}"
if [[ -n "${cause}${options}${fact}" ]]; then
  jq -ne --arg cause "${cause}" --arg options "${options}" --arg fact "${fact}" "${rules}"$'\n''hold_table.causes[$cause] as $c
    | $c != null and ($options | test("^[A-D]+$")) and ($options | split("") | . == unique and all(.[]; . as $o | $c.options | has($o)))
      and ($fact == "" and $cause != "pr-merged" or $fact == $c.fact)' >/dev/null 2>&1 ||
    usage "oe-hold.jq has no such cause, options, or fact: --cause ${cause} --options ${options}"
fi
bot_env "${repo}" || fail "cannot act as the Bot on ${repo}"

lang="$(bash "${dir}/../../create-pr/scripts/lang.sh")"
case $? in
0) lang="${lang%% *}" ;;
2) usage "Invalid reader's language" ;;
*) fail "cannot resolve the reader's language" ;;
esac
if [[ "${lang}" == ja ]]; then
  heading="### orchestrate-epicのセッションがこのIssueを人の判断待ちにしました"
  asking="orchestrate-epicのセッションの会話で、選択肢の記号か自由な文章で回答してください。"
  closing="orchestrate-epicのセッションの会話で回答してください。セッションが回答を記録すると、次のエージェントが読んで作業を再開します。"
else
  heading="### The orchestrate-epic session holds this Issue for the person"
  asking="Answer in the orchestrate-epic session's conversation, by an option's letter or in your own words."
  closing="Answer in the orchestrate-epic session's conversation. The session records the answer, and the next agent reads it and resumes the work."
fi

err="$(mktemp)" || fail "mktemp failed"
trap 'rm -f "${err}"' EXIT
hidden=""
if [[ -n "${cause}" ]]; then
  reason="$(jq -nr --arg cause "${cause}" --arg options "${options}" --arg lang "${lang}" --arg reason "${reason}" \
    "${rules}"$'\n''hold_question($cause; $options; $lang; $reason)' 2>"${err}")" || fail "writing the question failed: $(head -n1 "${err}")"
  closing="${asking}"
  # merged_pr in oe-facts.jq reads the merged PR on a line of its own.
  case "${fact}" in
  "") hidden=$'\n'"<!-- cause=${cause} -->" ;;
  pr) hidden=$'\n'"<!-- cause=${cause} -->"$'\n'"<!-- pr=${value} -->" ;;
  *) hidden=$'\n'"<!-- cause=${cause} ${fact}=${value} -->" ;;
  esac
fi
url="$(gh api -X POST "repos/${repo}/issues/${n}/comments" -f body="$(record_marker hold)$(session_line)${hidden}
${heading}

${reason}

---
${closing}" --jq '.html_url' 2>"${err}")" || fail "writing the hold on Issue #${n} failed: $(head -n1 "${err}")"
printf 'hold\t%s\n' "${url}"
