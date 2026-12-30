#!/usr/bin/env bats
# Tests for oe end: the end record it writes, and the removal of the start's worktree and branch.
#
# - The fake gh stores Issue state in JSON.
# - oe-end.sh runs from a directory where testdata/end-bin/oe stands in for oe worktree, so a test sees what oe end asks of it.
#   The last tests run the real oe worktree remove, with worktrees of a clone of a bare origin.
# - test-oe-watch.bats runs oe end with the real removal, after an Owner and after a Verifier.
# shellcheck disable=SC2292 # bats fails a mid-test [[ ]] only under bash 4.1+.

at=2027-01-15T07:00:00Z
start_id=0123456789abcdef0123456789abcdef
successor=fedcba9876543210fedcba9876543210

setup_file() {
  mkdir -p "${BATS_FILE_TMPDIR}/skills/orchestrate-epic/scripts" "${BATS_FILE_TMPDIR}/skills/create-pr"
  cd "${BATS_FILE_TMPDIR}/skills" || return 1
  ln -s "${BATS_TEST_DIRNAME}"/oe-*.sh "${BATS_TEST_DIRNAME}"/oe-*.jq "${BATS_TEST_DIRNAME}/testdata/end-bin/oe" orchestrate-epic/scripts/
  ln -s "${BATS_TEST_DIRNAME}/../../create-pr/scripts" create-pr/scripts
}

setup() {
  bats_require_minimum_version 1.5.0
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  cd "${tmp}" || return 1
  # oe ready keeps its cache here, so the cache never outlives a test.
  export XDG_CACHE_HOME="${tmp}/cache"
  export PATH="${BATS_TEST_DIRNAME}/testdata/path:${PATH}" OE_GITHUB="${tmp}/github.json" FAKE_OE_CALLS="${tmp}/oe-calls"
  export OE_NOW=1800000000 # 2027-01-15 08:00 UTC
  export GIT_CONFIG_GLOBAL="${tmp}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  lang en
  unset OE_WORKTREE_ROOT
  : >"${FAKE_OE_CALLS}"
}

# Sets the reader's language.
lang() {
  printf '[user]\nname = test\nemail = test@example.com\n[init]\ndefaultBranch = main\n[skills]\nlang = %s\n' "$1" >"${GIT_CONFIG_GLOBAL}"
}

issue_body() {
  jq -n --arg body "$1" '{issues: [{number: 5, branch: true, body: $body}]}' >"${OE_GITHUB}"
}

owner_marker() {
  issue_body "<!-- oe:working role=owner at=${at} start=${start_id} -->"
}

body() {
  jq -c '.issues[0].body' "${OE_GITHUB}"
}

# Prints how many comments Issue 5 holds.
comments() {
  jq '.issues[0].comments // [] | length' "${OE_GITHUB}"
}

# Prints the body of the first comment on Issue 5.
end_body() {
  jq -r '.issues[0].comments[0].body' "${OE_GITHUB}"
}

# Runs oe end for start $start_id on Issue 5, with the arguments given after the start ID.
end() {
  run --separate-stderr bash "${BATS_FILE_TMPDIR}/skills/orchestrate-epic/scripts/oe-end.sh" o/r 5 "${at}" "${start_id}" "$@"
}

@test "oe end records its start, preserving every byte of the Issue body, and removes that start's worktree" {
  issue_body $'Body.\r\n\r\n'"<!-- oe:working role=owner at=${at} session=s1 drafted=${at} start=${start_id} -->"$'\r\n'
  before="$(body)"

  # The end needs no clock, so a nonnumeric one is no reason to fail.
  OE_NOW='1 + 1' end

  [ "${status}" -eq 0 ]
  [ "$(body)" = "${before}" ]
  [ "$(comments)" -eq 1 ]
  [ "$(end_body)" = "<!-- oe:end -->
<!-- start=${start_id} -->" ]
  [ "$(cat "${FAKE_OE_CALLS}")" = "worktree remove 5 --start-id ${start_id}" ]
}

@test "an Owner that exited gets an end record with a heading, one line, and its fields folded below the start ID" {
  issue_body "<!-- oe:working role=owner at=${at} session=s1 start=${start_id} -->"
  fence='```'

  end exit:0 2027-01-15T07:47:10Z claude 2027-01-15T07:05:00Z

  [ "${status}" -eq 0 ]
  [ "$(end_body)" = "<!-- oe:end -->
<!-- start=${start_id} -->
### Owner ended

Exited with status 0 after 42m.

<details>
<summary>Fields</summary>

${fence}text
role=owner
start=${start_id}
at=2027-01-15T07:00:00Z
session=s1
harness=claude
ended=exit:0
stopped=2027-01-15T07:47:10Z
log=issue-5-${start_id}.log
${fence}

</details>" ]
}

@test "a Verifier stopped at the time limit gets an end record naming its short SHA, in the reader's language" {
  lang ja
  sha=abcdef0123456789abcdef0123456789abcdef01
  issue_body "<!-- oe:working role=verifier at=${at} sha=${sha} start=${start_id} -->"

  end limit 2027-01-15T09:00:05Z claude "${at}"

  [ "${status}" -eq 0 ]
  [ "$(end_body | sed -n 3,10p)" = '### abcdef0のVerifierが終了しました

制限時間に達したため、ウォッチャーが停止しました。実行時間は2時間0分です。

<details>
<summary>詳細</summary>

```text' ]
  end_body | grep -qx "sha=${sha}"
  end_body | grep -qx 'ended=limit'
  end_body | grep -qx 'stopped=2027-01-15T09:00:05Z'
}

@test "an agent the watcher stopped on a signal gets an end record that names the stop instead of the exit status" {
  owner_marker

  end signal 2027-01-15T08:05:00Z dsh "${at}"

  [ "${status}" -eq 0 ]
  [ "$(end_body | sed -n 3,5p)" = "### Owner ended

Stopped by the watcher on a signal after 1h 5m." ]
  end_body | grep -qx 'ended=signal'
  end_body | grep -qx 'harness=dsh'
}

@test "a start where no agent started gets an end record that says so, with no time run, in English when the reader's language cannot be resolved" {
  lang fr
  owner_marker

  end none 2027-01-15T07:00:01Z opencode ''

  [ "${status}" -eq 0 ]
  [[ "${stderr}" == *"reader's language"* ]] || false
  [ "$(end_body | sed -n 3,5p)" = "### Owner ended

No agent started." ]
  end_body | grep -qx 'ended=none'
  end_body | grep -qx 'stopped=2027-01-15T07:00:01Z'
}

@test "an agent that ran under a minute shows its seconds, and a session ID holding a slash and an unknown harness are left out" {
  lang ja
  issue_body "<!-- oe:working role=owner at=${at} session=home/me start=${start_id} -->"

  end exit:3 2027-01-15T07:00:42Z unknown "${at}"

  [ "${status}" -eq 0 ]
  [ "$(end_body | sed -n 3,5p)" = "### Ownerが終了しました

終了ステータス3で終了しました。実行時間は42秒です。" ]
  [ -z "$(end_body | grep -E '^(session|harness)=')" ]
  [[ "$(end_body)" != *home/me* ]] || false
}

@test "a different start, or a marker that is missing or holds an inline end time, prevents both effects" {
  owner_marker
  before="$(cat "${OE_GITHUB}")"
  at=2027-01-15T07:01:00Z end
  [ "${status}" -eq 4 ]
  start_id="${successor}" end
  [ "${status}" -eq 4 ]
  [ "$(cat "${OE_GITHUB}")" = "${before}" ]

  issue_body 'Body with no marker.'
  end
  [ "${status}" -eq 4 ]
  [ "$(comments)" -eq 0 ]

  issue_body "<!-- oe:working role=owner at=${at} start=${start_id} ended=2027-01-15T07:30:00Z -->"
  end
  [ "${status}" -eq 4 ]
  [ "$(comments)" -eq 0 ]
  [ ! -s "${FAKE_OE_CALLS}" ]
}

@test "a failed read or write leaves the worktree available for a retry" {
  owner_marker
  while IFS='|' read -r call reason; do
    GH_FAIL="${call}" end
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *"${reason}"* ]] || false
  done <<'ROWS'
repos/o/r/issues/5|reading the body of Issue #5 failed
comments?per_page=100|reading the comments of Issue #5 failed
-X POST|recording the end of Issue #5 failed
ROWS
  [ "$(comments)" -eq 0 ]
  [ ! -s "${FAKE_OE_CALLS}" ]
}

@test "a removal that fails exits 1 and one that is no longer this start's exits 4, and calling oe end again reuses the first record" {
  owner_marker
  FAKE_REMOVE_STATUS=1 end
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *"cannot remove its worktree"* ]] || false
  FAKE_REMOVE_STATUS=4 end
  [ "${status}" -eq 4 ]
  end
  [ "${status}" -eq 0 ]
  [ "$(comments)" -eq 1 ]
  [ "$(grep -c '^worktree remove 5 --start-id' "${FAKE_OE_CALLS}")" -eq 3 ]
}

@test "completion preserves a replacement marker and an Issue edit made after the marker read" {
  export OE_GITHUB_AFTER_MARKER="${tmp}/after.json"
  issue_body "Maintainer edit.

<!-- oe:working role=owner at=2027-01-15T07:30:00Z start=${successor} -->"
  mv "${OE_GITHUB}" "${OE_GITHUB_AFTER_MARKER}"
  after="$(jq -c '.issues[0].body' "${OE_GITHUB_AFTER_MARKER}")"
  owner_marker

  PATH="${BATS_TEST_DIRNAME}/testdata/end-bin:${PATH}" end

  [ "${status}" -eq 0 ]
  [ "$(body)" = "${after}" ]
  [ "$(comments)" -eq 1 ]
}

@test "an invalid start ID, argument count, way of ending, or launch or stop time ends nothing" {
  owner_marker
  while IFS='|' read -r id rest; do
    # shellcheck disable=SC2086 # Each word of rest is one argument.
    start_id="${id}" end ${rest}
    [ "${status}" -eq 2 ] || {
      echo "not refused: ${id} ${rest}"
      return 1
    }
  done <<ROWS
bad-id|
${start_id}|crashed 2027-01-15T07:42:10Z claude ${at}
${start_id}|exit:0 tomorrow claude ${at}
${start_id}|exit:0 2027-01-15T07:42:10Z claude yesterday
${start_id}|exit:0 2027-01-15T07:42:10Z claude
ROWS
  run bash "${BATS_FILE_TMPDIR}/skills/orchestrate-epic/scripts/oe-end.sh" o/r 5 "${at}"
  [ "${status}" -eq 2 ]
  [ "$(comments)" -eq 0 ]
  [ ! -s "${FAKE_OE_CALLS}" ]
}

@test "oe ready ends a start at its first trusted record in either form, even when newer comments fill the page, and no other start" {
  jq -n --arg id "${start_id}" --arg other "${successor}" --arg at "${at}" '
    "<!-- oe:end -->\n<!-- start=\($id) -->" as $end
    | ($end + "\n### Owner ended\n\nExited with status 0 after 58m.\n\n<details>\n<summary>Fields</summary>\n\n```text\nended=exit:0\n```\n\n</details>") as $new_end
    | def issue($n; $start; $comments): {number: $n, branch: true, body: "<!-- oe:working role=owner at=\($at) start=\($start) -->", comments: $comments};
    {issues: [
      issue(5; $id; [{by: "NONE", at: "07:15", body: $end}, {by: "OWNER", at: "07:58", body: $end}, {by: "OWNER", at: "07:59", body: $end}]
        + [range(100) | {by: "NONE", at: "08:00", body: "Comment"}]),
      issue(6; $id; [{by: "OWNER", at: "07:59", body: $new_end}]),
      issue(7; $id; [{by: "OWNER", at: "07:58", body: $new_end}]),
      issue(8; $other; [{by: "OWNER", at: "07:58", body: $end}])]}' >"${OE_GITHUB}"

  run bash "${BATS_TEST_DIRNAME}/oe" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(cut -f1,2 <<<"${output}")" = $'5\thold\n6\twait-agent\n7\thold\n8\twait-agent' ]
  [[ "${lines[0]}" == *"ended at 2027-01-15T07:58:00Z"* ]] || false
  [[ "${lines[2]}" == *"ended at 2027-01-15T07:58:00Z"* ]] || false
}

# Makes a clone with the worktree of start $start_id, and a second worktree on the same branch, so the branch cannot be deleted.
clone_with_worktree() {
  git init -q --bare "${tmp}/origin.git"
  git clone -q "${tmp}/origin.git" "${tmp}/shared" 2>/dev/null
  cd "${tmp}/shared" || return 1
  git commit -q --allow-empty -m base
  git push -q origin main HEAD:refs/heads/feat/issue-5
  wt="${tmp}/shared-oe/issue-5"
  worktree add 5 --start-id "${start_id}"
  # A branch checked out elsewhere cannot be deleted, even with -D.
  git worktree add -q --force "${tmp}/other-worktree" feat/issue-5
}

worktree() {
  bash "${BATS_TEST_DIRNAME}/oe" worktree "$@" >/dev/null 2>&1
}

@test "removing a start's worktree again deletes the branch after an earlier deletion failure" {
  clone_with_worktree
  run worktree remove 5 --start-id "${start_id}"
  [ "${status}" -eq 1 ]
  [ ! -e "${wt}" ]
  git show-ref --verify --quiet refs/heads/feat/issue-5

  git worktree remove "${tmp}/other-worktree"
  worktree remove 5 --start-id "${start_id}"

  run git show-ref --verify --quiet refs/heads/feat/issue-5
  [ "${status}" -eq 1 ]
}

@test "removing a start's worktree again preserves a branch that advanced, a successor's worktree, and a branch the successor reused" {
  clone_with_worktree
  run worktree remove 5 --start-id "${start_id}"
  [ "${status}" -eq 1 ]
  git -C "${tmp}/other-worktree" commit -q --allow-empty -m 'new work'
  head="$(git -C "${tmp}/other-worktree" rev-parse HEAD)"
  git worktree remove "${tmp}/other-worktree"

  run worktree remove 5 --start-id "${start_id}"
  [ "${status}" -eq 4 ]
  [ "$(git rev-parse refs/heads/feat/issue-5)" = "${head}" ]

  worktree add 5 --start-id "${successor}"
  echo 'uncommitted work' >"${wt}/successor"
  run worktree remove 5 --start-id "${start_id}"
  [ "${status}" -eq 4 ]
  [ "$(cat "${wt}/successor")" = "uncommitted work" ]

  git worktree remove --force "${wt}"
  worktree remove 5 --start-id "${start_id}"
  git show-ref --verify --quiet refs/heads/feat/issue-5
}
