#!/usr/bin/env bash
# oe end
#
# Records that an agent ended, then removes its worktree through oe worktree.
# oe ready gives GitHub 2 minutes from the end to show a result before it holds the Issue.
#
# Usage
#
#   oe end <owner/repo> <issue-number> <start-time> <start-id> [<ended> <stopped-at> <harness> <launched-at>]
#
# - The watcher oe start leaves runs it with the starting marker's time and unique ID once its agent has stopped,
#   with how the agent ended, the UTC time it stopped, the session's harness, and the UTC time it launched.
#   <launched-at> is empty when no agent started. It is used only for the visible duration.
# - <ended> is exit:<status> when the agent exited, limit when the watcher stopped it at the time limit, signal when
#   the watcher stopped it on a signal, and none when no agent started. A stop is named instead of the exit status it caused.
# - Without those four, as an older watcher runs it, the record holds only the start ID, the earlier form.
# - Run it from the shared checkout. Cleanup requires a worktree marked with the same start ID.
# - The end is a comment keyed by the start ID. GitHub supplies its timestamp. A concurrent
#   Issue edit or marker replacement is safe because this command only appends a comment.
# - The first trusted end record determines the end time. A retry can finish cleanup without
#   moving that time. If the GitHub write fails, the worktree stays for a retry.
# - After the start ID, the record shows a person a heading and one line, in the language create-pr's lang.sh
#   resolves, or in English when it resolves none, and folds the fields below them, in one form whatever that language:
#
#   <!-- oe:end -->
#   <!-- start=<start ID> -->
#   ### Owner ended
#
#   Exited with status 0 after 42m.
#
#   <details>
#   <summary>Fields</summary>
#
#   ```text
#   role=<owner|verifier>
#   start=<start ID>
#   at=<UTC start time>
#   [sha=<SHA>]
#   [session=<session ID>]
#   [harness=<claude|opencode|dsh>]
#   ended=<ended>
#   stopped=<stopped-at>
#   log=<run log's file name>
#   ```
#
#   </details>
#
# - The role, start time, SHA, and session ID come from the working marker. A session ID that oe start would leave
#   out of the marker, and a harness oe start never runs, are left out. The record holds no output of the agent,
#   no host name, and no path, because a public repository would publish them.
#
# Exit codes
#
# | Code | Meaning |
# |---|---|
# | 0 | The end is recorded and any matching worktree was removed with its local branch |
# | 1 | A GitHub read or write, or removing the worktree, failed |
# | 2 | The arguments are invalid |
# | 4 | The working marker is missing or belongs to another start, or local cleanup no longer belongs to this start |
set -uo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-config.sh"
# shellcheck source-path=SCRIPTDIR
source "${dir}/oe-bot.sh"

usage() {
  echo "$1" >&2
  echo "Usage: oe end <owner/repo> <issue-number> <start-time> <start-id> [<ended> <stopped-at> <harness> <launched-at>]" >&2
  exit 2
}

fail() {
  echo "oe end: $1" >&2
  exit 1
}

[[ $# -eq 4 || $# -eq 8 ]] ||
  usage "Expected <owner/repo>, <issue-number>, <start-time>, and <start-id>, then optionally <ended>, <stopped-at>, <harness>, and <launched-at>"
repo="$1"
n="$2"
at="$3"
start_id="$4"
ended="${5:-}"
stopped_at="${6:-}"
harness="${7:-}"
launched_at="${8:-}"
utc_time='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
[[ "${repo}" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "Invalid repository: ${repo}"
[[ "${n}" =~ ^[1-9][0-9]*$ ]] || usage "Invalid Issue number: ${n}"
[[ "${at}" =~ ${utc_time} ]] || usage "Invalid start time: ${at}"
[[ "${start_id}" =~ ^[0-9a-f]{32}$ ]] || usage "Invalid start ID: ${start_id}"
if (($# == 8)); then
  [[ "${ended}" =~ ^(exit:[0-9]{1,3}|limit|signal|none)$ ]] || usage "Invalid way the agent ended: ${ended}"
  [[ "${stopped_at}" =~ ${utc_time} ]] || usage "Invalid stop time: ${stopped_at}"
  [[ ( "${ended}" == none && -z "${launched_at}" ) || "${launched_at}" =~ ${utc_time} ]] || usage "Invalid launch time: ${launched_at}"
fi

# Prints what follows the start ID in the end record: the heading and the line in the reader's language, and the
# folded fields, from the working marker $1 as working_marker in oe-marker.jq reads it.
end_details() {
  local lang role sha session known="" entry secs=0 h m ran label heading line summary
  # Failing here would leave no end record, and the Issue would wait for the marker to expire, so English stands in.
  if lang="$(bash "${dir}/../../create-pr/scripts/lang.sh")"; then
    lang="${lang%% *}"
  else
    echo "oe end: cannot resolve the reader's language, so the end record is in English" >&2
    lang=en
  fi
  role="$(jq -r '.role' <<<"$1")" || fail "cannot read the working marker's role"
  sha="$(jq -r '.sha // ""' <<<"$1")" || fail "cannot read the working marker's SHA"
  session="$(jq -r '.session // ""' <<<"$1")" || fail "cannot read the working marker's session ID"
  valid_session_id "${session}" || session=""
  for entry in "${harness_variables[@]}"; do
    [[ "${entry##*:}" == "${harness}" ]] && known="${harness}"
  done
  if [[ -n "${launched_at}" ]]; then
    secs="$(jq -nr --arg start "${launched_at}" --arg stop "${stopped_at}" '[($stop | fromdateiso8601) - ($start | fromdateiso8601), 0] | max')" ||
      fail "cannot compute how long the agent ran"
  fi
  h=$((secs / 3600)) m=$((secs % 3600 / 60))
  label=Owner
  [[ "${role}" == owner ]] || label=Verifier
  if [[ "${lang}" == ja ]]; then
    if ((secs < 60)); then ran="${secs}秒"; elif ((h == 0)); then ran="${m}分"; else ran="${h}時間${m}分"; fi
    heading="### ${sha:+${sha:0:7}の}${label}が終了しました"
    case "${ended}" in
    exit:*) line="終了ステータス${ended#exit:}で終了しました。実行時間は${ran}です。" ;;
    limit) line="制限時間に達したため、ウォッチャーが停止しました。実行時間は${ran}です。" ;;
    signal) line="シグナルを受けたウォッチャーが停止しました。実行時間は${ran}です。" ;;
    none) line="エージェントは起動しませんでした。" ;;
    esac
    summary="詳細"
  else
    if ((secs < 60)); then ran="${secs}s"; elif ((h == 0)); then ran="${m}m"; else ran="${h}h ${m}m"; fi
    heading="### ${label}${sha:+ for ${sha:0:7}} ended"
    case "${ended}" in
    exit:*) line="Exited with status ${ended#exit:} after ${ran}." ;;
    limit) line="Stopped by the watcher at the time limit after ${ran}." ;;
    signal) line="Stopped by the watcher on a signal after ${ran}." ;;
    none) line="No agent started." ;;
    esac
    summary="Fields"
  fi
  printf '%s\n\n%s\n\n<details>\n<summary>%s</summary>\n\n```text\n' "${heading}" "${line}" "${summary}"
  printf 'role=%s\nstart=%s\nat=%s\n' "${role}" "${start_id}" "${at}"
  [[ -z "${sha}" ]] || printf 'sha=%s\n' "${sha}"
  [[ -z "${session}" ]] || printf 'session=%s\n' "${session}"
  [[ -z "${known}" ]] || printf 'harness=%s\n' "${known}"
  printf 'ended=%s\nstopped=%s\nlog=%s\n```\n\n</details>' "${ended}" "${stopped_at}" "$(run_log_name "${n}" "${start_id}")"
}

bot_env_start "${repo}" || fail "cannot act as the Bot on ${repo}"
bot="$(bot_def)" || exit 1
rules="${bot}"$'\n'"$(marker_jq_prelude)"
rules+="$(printf '\n%s\n%s\n' "$(<"${dir}/oe-records.jq")" "$(<"${dir}/oe-marker.jq")")"
err="$(mktemp)" || fail "mktemp failed"
trap 'rm -f "${err}"' EXIT

body="$(gh_read api "repos/${repo}/issues/${n}" --jq '.body // ""' 2>"${err}")" ||
  fail "reading the body of Issue #${n} failed: $(head -n1 "${err}")"
marker="$(jq -nc --arg body "${body}" "${rules}"$'\n''$body | working_marker' 2>"${err}")" ||
  fail "reading the working marker of Issue #${n} failed: $(head -n1 "${err}")"
if ! jq -e --arg at "${at}" --arg id "${start_id}" '.at == $at and .id == $id' <<<"${marker}" >/dev/null; then
  echo "oe end: Issue #${n} has no working marker for start ${start_id} at ${at}" >&2
  exit 4
fi

comments="$(read_issue_comments "${repo}" "${n}" 2>"${err}")" ||
  fail "reading the comments of Issue #${n} failed: $(head -n1 "${err}")"
end_at="$(jq -r --argjson marker "${marker}" "${rules}"$'\n''end_time($marker.id) // empty' <<<"${comments}" 2>"${err}")" ||
  fail "reading the end time of Issue #${n} failed: $(head -n1 "${err}")"
if [[ -z "${end_at}" ]]; then
  record="$(printf '%s\n<!-- start=%s -->' "$(record_marker end)" "${start_id}")"
  if [[ -n "${ended}" ]]; then
    details="$(end_details "${marker}")" || exit 1
    record+=$'\n'"${details}"
  fi
  gh api -X POST "repos/${repo}/issues/${n}/comments" -f body="${record}" >/dev/null 2>"${err}" ||
    fail "recording the end of Issue #${n} failed: $(head -n1 "${err}")"
fi

bash "${dir}/oe" worktree remove "${n}" --start-id "${start_id}"
case $? in
0) exit 0 ;;
4) exit 4 ;;
*) fail "recorded the end of Issue #${n}, but cannot remove its worktree" ;;
esac
