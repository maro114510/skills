#!/usr/bin/env bash
# oe hold
#
# Records that an Issue waits on the person, with the reason oe ready gave, as one Issue comment.
# oe ready then gives the Issue wait-answer until the session records the person's answer with oe question --answer.
#
# Usage
#
#   oe hold <owner/repo> <issue-number> <reason> [<cause>]
#
# - The cause is one hold_text names. The comment then says, under the reason, what the person decides and what they can do.
# - oe ready prints this command, filled in, as the fourth field of each hold line.
# - Only the orchestrate-epic session runs it. The session also shows the reason in its conversation, because the comment is the record of the wait, never its only notice.
# - The comment is written in the language create-pr's lang.sh resolves:
#
#   <!-- oe:hold -->
#   <!-- session=<ID> harness=<harness> -->
#   <!-- pr=<number> -->
#   ### The orchestrate-epic session holds this Issue for the person
#
#   <reason>
#
#   <what the person decides>
#   <what they can do>
#
#   ---
#   Answer in the orchestrate-epic session's conversation. ...
#
# - The hidden line names the session that ran this command and its harness, read as oe start reads them for the working marker,
#   so a person traces the hold to that session's log. A field that is unknown is left out, and so is the line when both are.
# - The pr line is written only when the reason is exactly the one oe ready gives for a PR that merged with the Issue open, `PR #<number> merged; the Issue is still open`.
#   It names that PR, so oe ready releases the merged PR only for an answer to this hold, and not for an answer to another hold or question.
#
# Exit codes
#
# | Code | Meaning | Changed on GitHub |
# |---|---|---|
# | 0 | The hold was written, and hold and the comment's URL printed, separated by a tab | One Issue comment |
# | 1 | A GitHub write failed, or the reader's language could not be resolved | Nothing |
# | 2 | The arguments are invalid, the cause is unknown, or the reason is empty | Nothing |
set -uo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-bot.sh"

usage() {
  echo "$1" >&2
  echo "Usage: oe hold <owner/repo> <issue-number> <reason> [<cause>]" >&2
  exit 2
}

fail() {
  echo "oe hold: $1" >&2
  exit 1
}

# Prints what the person decides for the cause $2 and what they can do, in the language $1, and fails for an unknown cause.
hold_text() {
  case "$1 $2" in
  "en pr-closed") printf '%s\n' "Decide whether work on this Issue continues." "You can: delete the Issue branch or reopen the PR on GitHub, then reply in the session to continue; or close the Issue as not planned on GitHub." ;;
  "ja pr-closed") printf '%s\n' "判断すること: このIssueの作業を続けるか。" "できること: 続けるなら、GitHubでIssueのブランチを削除するかPRを再オープンしてから、セッションで返信する。やめるなら、GitHubでIssueをnot plannedとして閉じる。" ;;
  "en pr-merged") printf '%s\n' "Decide whether the merge completed the Issue." "You can: close the Issue on GitHub; or, to continue the remaining work, delete the Issue branch if it holds nothing newer than the merge, then reply in the session." ;;
  "ja pr-merged") printf '%s\n' "判断すること: このマージでIssueが完了したか。" "できること: 完了なら、GitHubでIssueを閉じる。残りの作業を続けるなら、Issueのブランチにマージ後の変更がなければ削除してから、セッションで返信する。" ;;
  "en dependency-dropped") printf '%s\n' "Decide how to go on without the dropped dependency." "You can: replace or remove the dependency on GitHub, then reply in the session." ;;
  "ja dependency-dropped") printf '%s\n' "判断すること: 完了せずに閉じられた依存先をどうするか。" "できること: GitHubで依存先を差し替えるか外してから、セッションで返信する。" ;;
  "en owner-no-result") printf '%s\n' "Decide who continues the work." "You can: reply in the session to have an agent try again; delete the Issue branch on GitHub, then reply in the session to start over; or finish the work yourself on GitHub, without replying in the session." ;;
  "ja owner-no-result") printf '%s\n' "判断すること: 誰が作業を続けるか。" "できること: エージェントにもう一度任せるなら、セッションで返信する。最初からやり直すなら、GitHubでIssueのブランチを削除してから返信する。自分で仕上げるなら、セッションには返信せずGitHubで進める。" ;;
  "en verifier-no-result") printf '%s\n' "Decide how to finish the verification." "You can: ask in the session to have the same commit judged again; reply in the session to have an agent investigate or change the work; or take over the PR on GitHub, without replying in the session." ;;
  "ja verifier-no-result") printf '%s\n' "判断すること: 検証をどう終えるか。" "できること: 同じコミットの再判定をセッションで頼む。エージェントに調査か修正を任せるなら、セッションで返信する。自分で引き取るなら、セッションには返信せずGitHubで進める。" ;;
  "en repair-cap") printf '%s\n' "Decide who repairs the PR, or whether to start over." "You can: reply in the session to allow another repair; delete the Issue branch on GitHub, then reply in the session to start over; or take over the PR on GitHub, without replying in the session." ;;
  "ja repair-cap") printf '%s\n' "判断すること: 誰がPRを直すか、最初からやり直すか。" "できること: もう一度の修正を認めるなら、セッションで返信する。やり直すなら、GitHubでIssueのブランチを削除してから返信する。自分で引き取るなら、セッションには返信せずGitHubで進める。" ;;
  "en no-checks") printf '%s\n' "Decide who fixes the missing checks." "You can: reply in the session to have an agent investigate; get the checks to run on GitHub, then ask in the session to have the same commit judged; or take over the PR on GitHub, without replying in the session." ;;
  "ja no-checks") printf '%s\n' "判断すること: 動いていないチェックに誰が対応するか。" "できること: エージェントに調査を任せるなら、セッションで返信する。GitHubでチェックを動かしたなら、同じコミットの判定をセッションで頼む。自分で引き取るなら、セッションには返信せずGitHubで進める。" ;;
  "en verify-failed") printf '%s\n' "Decide how to address the failed verification." "You can: reply in the session to have an agent address the failed criteria; ask in the session to have the same commit judged again; or take over the PR on GitHub, without replying in the session." ;;
  "ja verify-failed") printf '%s\n' "判断すること: 検証の失敗にどう対応するか。" "できること: エージェントに対応を任せるなら、セッションで返信する。同じコミットの再判定をセッションで頼む。自分で引き取るなら、セッションには返信せずGitHubで進める。" ;;
  "en verified-draft") printf '%s\n' "Decide what the draft PR still needs." "You can: reply in the session to have an agent do the remaining work; ask in the session to have the same commit judged again; or mark the PR ready for review and merge it on GitHub, without replying in the session." ;;
  "ja verified-draft") printf '%s\n' "判断すること: ドラフトのPRに何がまだ必要か。" "できること: エージェントに残りの作業を任せるなら、セッションで返信する。同じコミットの再判定をセッションで頼む。このまま進めるなら、セッションには返信せずGitHubでready for reviewにしてマージする。" ;;
  *) return 1 ;;
  esac
}

[[ $# -eq 3 || $# -eq 4 ]] || usage "Expected <owner/repo> <issue-number> <reason> [<cause>]"
[[ "$1" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "Invalid repository: $1"
[[ "$2" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Issue number: $2"
[[ "$3" =~ [^[:space:]] ]] || usage "The reason is empty"
repo="$1"
n="$2"
reason="$3"
bot_env "${repo}" || fail "cannot act as the Bot on ${repo}"

lang="$(bash "${dir}/../../create-pr/scripts/lang.sh")"
case $? in
0) lang="${lang%% *}" ;;
2) usage "Invalid reader's language" ;;
*) fail "cannot resolve the reader's language" ;;
esac
text=""
if [[ $# -eq 4 ]]; then
  text="$(hold_text "${lang}" "$4")" || usage "Unknown cause: $4"
  text=$'\n\n'"${text}"
fi
if [[ "${lang}" == ja ]]; then
  heading="### orchestrate-epicのセッションがこのIssueを人の判断待ちにしました"
  closing="orchestrate-epicのセッションの会話で回答してください。セッションが回答を記録すると、次のエージェントが読んで作業を再開します。"
else
  heading="### The orchestrate-epic session holds this Issue for the person"
  closing="Answer in the orchestrate-epic session's conversation. The session records the answer, and the next agent reads it and resumes the work."
fi

err="$(mktemp)" || fail "mktemp failed"
trap 'rm -f "${err}"' EXIT
merged_pr=""
if [[ "${reason}" =~ ^PR\ \#([1-9][0-9]*)\ merged\;\ the\ Issue\ is\ still\ open$ ]]; then
  merged_pr=$'\n'"<!-- pr=${BASH_REMATCH[1]} -->"
fi
url="$(gh api -X POST "repos/${repo}/issues/${n}/comments" -f body="$(record_marker hold)$(session_line)${merged_pr}
${heading}

${reason}${text}

---
${closing}" --jq '.html_url' 2>"${err}")" || fail "writing the hold on Issue #${n} failed: $(head -n1 "${err}")"
printf 'hold\t%s\n' "${url}"
