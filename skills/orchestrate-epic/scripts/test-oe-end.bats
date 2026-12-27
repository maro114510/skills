#!/usr/bin/env bats
# The fake gh stores Issue state in JSON. A bare origin and its clones provide real Git worktrees.
# shellcheck disable=SC2292 # bats fails a mid-test [[ ]] only under bash 4.1+.

load testdata/version-helpers

setup() {
  bats_require_minimum_version 1.5.0
  # oe ready keeps its cache here, so the cache never outlives a test.
  export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache"
  oe="${BATS_TEST_DIRNAME}/oe"
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  mkdir -p "${tmp}/bin"
  export OE_TEST_SCRIPTS="${BATS_TEST_DIRNAME}" OE_TEST_TMP="${tmp}"
  cat >"${tmp}/bin/gh" <<'SH'
#!/usr/bin/env bash
if [[ -f "${OE_TEST_TMP}/after-marker-read" && "$2" == "repos/o/r/issues/5/comments?per_page=100" ]]; then
  bash "${OE_TEST_TMP}/after-marker-read" || exit 99
fi
exec bash "${OE_TEST_SCRIPTS}/testdata/fake-gh.sh" "$@"
SH
  chmod +x "${tmp}/bin/gh"
  # Some tests run in a clone, where the version log asks for the install record and the harness version.
  fake_version_commands "${tmp}/bin"
  export PATH="${tmp}/bin:${PATH}" OE_GITHUB="${tmp}/github.json"
  export OE_NOW=1800000000 # 2027-01-15 08:00 UTC
  export GIT_CONFIG_GLOBAL="${tmp}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  git config --global user.name test
  git config --global user.email test@example.com
  git config --global init.defaultBranch main
  unset OE_WORKTREE_ROOT

  git init -q --bare "${tmp}/origin.git"
  git clone -q "${tmp}/origin.git" "${tmp}/seed" 2>/dev/null
  git -C "${tmp}/seed" commit -q --allow-empty -m base
  git -C "${tmp}/seed" push -q origin main HEAD:refs/heads/feat/issue-5
  git clone -q "${tmp}/origin.git" "${tmp}/shared"
  cd "${tmp}/shared" || return 1
  wt="${tmp}/shared-oe/issue-5"
  at=2027-01-15T07:00:00Z
  start_id=0123456789abcdef0123456789abcdef
  export OE_TEST_SUCCESSOR=fedcba9876543210fedcba9876543210
}

issue_body() {
  jq -n --arg body "$1" '{issues: [{number: 5, branch: true, body: $body}]}' >"${OE_GITHUB}"
}

body() {
  jq -c '.issues[0].body' "${OE_GITHUB}"
}

end_records() {
  jq '[.issues[0].comments[]? | select(.body | startswith("<!-- oe:end -->"))] | length' "${OE_GITHUB}"
}

owner_worktree() {
  issue_body "<!-- oe:working role=owner at=${at} start=${start_id} -->"
  bash "${oe}" worktree add 5 --start-id "${start_id}" >/dev/null
}

@test "oe end records its start and removes its worktree and branch, preserving every byte of the Issue body" {
  issue_body $'Body.\r\n\r\n'"<!-- oe:working role=owner at=${at} session=s1 start=${start_id} -->"$'\r\n'
  before="$(body)"
  bash "${oe}" worktree add 5 --start-id "${start_id}" >/dev/null

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"

  [ "${status}" -eq 0 ]
  [ "$(body)" = "${before}" ]
  [ "$(end_records)" -eq 1 ]
  [ "$(jq -r '.issues[0].comments[0].body' "${OE_GITHUB}")" = "<!-- oe:end -->
<!-- start=${start_id} -->" ]
  [ ! -e "${wt}" ]
  run git show-ref --verify --quiet refs/heads/feat/issue-5
  [ "${status}" -ne 0 ]
}

@test "oe end records the start of a marker that holds the time oe converted the PR to a draft" {
  issue_body "<!-- oe:working role=owner at=${at} session=s1 drafted=${at} start=${start_id} -->"
  before="$(body)"
  bash "${oe}" worktree add 5 --start-id "${start_id}" >/dev/null

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"

  [ "${status}" -eq 0 ]
  [ "$(body)" = "${before}" ]
  [ "$(end_records)" -eq 1 ]
  [ ! -e "${wt}" ]
}

@test "oe end records a Verifier's start and removes its detached worktree" {
  sha="$(git rev-parse HEAD)"
  issue_body "<!-- oe:working role=verifier at=${at} sha=${sha} start=${start_id} -->"
  bash "${oe}" worktree add 5 --detach --start-id "${start_id}" >/dev/null

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"

  [ "${status}" -eq 0 ]
  [ "$(end_records)" -eq 1 ]
  [ ! -e "${wt}" ]
}

@test "oe end records the end and removes the worktree with a nonnumeric OE_NOW" {
  owner_worktree

  OE_NOW='1 + 1' run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"

  [ "${status}" -eq 0 ]
  [ "$(end_records)" -eq 1 ]
  [ ! -e "${wt}" ]
}

@test "a different start or a missing current marker prevents both effects" {
  owner_worktree
  run --separate-stderr bash "${oe}" end o/r 5 2027-01-15T07:01:00Z "${start_id}"
  [ "${status}" -eq 4 ]
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${OE_TEST_SUCCESSOR}"
  [ "${status}" -eq 4 ]
  issue_body 'Body with no marker.'
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 4 ]
  [ "$(end_records)" -eq 0 ]
  [ -d "${wt}" ]
}

@test "a marker with an inline end time is no marker, so oe end writes no record for it" {
  issue_body "<!-- oe:working role=owner at=${at} start=${start_id} ended=2027-01-15T07:30:00Z -->"

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"

  [ "${status}" -eq 4 ]
  [ "$(end_records)" -eq 0 ]
}

@test "a failed read or write leaves the worktree available for a retry" {
  owner_worktree
  GH_FAIL='repos/o/r/issues/5' run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *"reading the body of Issue #5 failed"* ]]
  GH_FAIL='comments?per_page=100' run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *"reading the comments of Issue #5 failed"* ]]
  GH_FAIL='-X POST' run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *"recording the end of Issue #5 failed"* ]]
  [ "$(end_records)" -eq 0 ]
  [ -d "${wt}" ]
}

@test "a second oe end call reuses the first completion record" {
  owner_worktree
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 0 ]
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 0 ]
  [ "$(end_records)" -eq 1 ]
}

@test "retrying oe end deletes the branch after an earlier deletion failure" {
  owner_worktree
  # A branch checked out elsewhere cannot be deleted, even with -D.
  git worktree add -q --force "${tmp}/other-worktree" feat/issue-5
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 1 ]
  [ ! -e "${wt}" ]
  git show-ref --verify --quiet refs/heads/feat/issue-5

  git worktree remove "${tmp}/other-worktree"
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 0 ]
  [ "$(end_records)" -eq 1 ]
  run git show-ref --verify --quiet refs/heads/feat/issue-5
  [ "${status}" -ne 0 ]
}

@test "retrying oe end preserves a branch reused by a successor" {
  owner_worktree
  git worktree add -q --force "${tmp}/other-worktree" feat/issue-5
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 1 ]
  git worktree remove "${tmp}/other-worktree"

  bash "${oe}" worktree add 5 --start-id "${OE_TEST_SUCCESSOR}" >/dev/null
  git worktree remove "${wt}"
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 0 ]
  git show-ref --verify --quiet refs/heads/feat/issue-5
}

@test "retrying oe end preserves a branch that advanced after the worktree was removed" {
  owner_worktree
  git worktree add -q --force "${tmp}/other-worktree" feat/issue-5
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 1 ]
  git -C "${tmp}/other-worktree" commit -q --allow-empty -m 'new work'
  head="$(git -C "${tmp}/other-worktree" rev-parse HEAD)"
  git worktree remove "${tmp}/other-worktree"

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 4 ]
  [ "$(git rev-parse refs/heads/feat/issue-5)" = "${head}" ]
}

@test "readiness uses the first trusted completion even when newer comments fill the GraphQL page" {
  issue_body "<!-- oe:working role=owner at=${at} start=${start_id} -->"
  jq --arg id "${start_id}" '
    "<!-- oe:end -->\n<!-- start=\($id) -->" as $end
    | .issues[0].comments = (
        [{by: "NONE", at: "07:15", body: $end}, {by: "OWNER", at: "07:58", body: $end},
         {by: "OWNER", at: "07:59", body: $end}] + [range(100) | {by: "NONE", at: "08:00", body: "Comment"}])' \
    "${OE_GITHUB}" >"${tmp}/issue.json"
  mv "${tmp}/issue.json" "${OE_GITHUB}"

  OE_NOW=1799999940 run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [[ "${output}" == *$'5\twait-agent\t'* ]]
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [[ "${output}" == *$'5\thold\t'*"ended at 2027-01-15T07:58:00Z"* ]]
}

@test "completion preserves a replacement marker and an Issue edit made after the marker read" {
  owner_worktree
  cat >"${tmp}/after-marker-read" <<'SH'
body="Maintainer edit.

<!-- oe:working role=owner at=2027-01-15T07:30:00Z start=${OE_TEST_SUCCESSOR} -->"
jq --arg body "${body}" '.issues[0].body = $body' "${OE_GITHUB}" >"${OE_TEST_TMP}/edited"
mv "${OE_TEST_TMP}/edited" "${OE_GITHUB}"
SH
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 0 ]
  [ "$(jq -r '.issues[0].body' "${OE_GITHUB}")" = "Maintainer edit.

<!-- oe:working role=owner at=2027-01-15T07:30:00Z start=${OE_TEST_SUCCESSOR} -->" ]
  [ "$(end_records)" -eq 1 ]
  OE_NOW=1800000120 run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [[ "${output}" == *$'5\twait-agent\t'* ]]
}

@test "retrying cleanup preserves a successor's worktree created after the marker read" {
  owner_worktree
  # Simulate a prior successful write with cleanup still pending.
  jq --arg id "${start_id}" '.issues[0].comments = [{by: "OWNER", at: "07:58", body: "<!-- oe:end -->\n<!-- start=\($id) -->"}]' \
    "${OE_GITHUB}" >"${tmp}/issue.json"
  mv "${tmp}/issue.json" "${OE_GITHUB}"
  cat >"${tmp}/after-marker-read" <<'SH'
bash "${OE_TEST_SCRIPTS}/oe" worktree add 5 --start-id "${OE_TEST_SUCCESSOR}" >/dev/null || exit 1
printf 'uncommitted work\n' >"${OE_TEST_TMP}/shared-oe/issue-5/successor"
SH
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"
  [ "${status}" -eq 4 ]
  [ "$(end_records)" -eq 1 ]
  [ "$(cat "${wt}/successor")" = "uncommitted work" ]
}

@test "end run from a separate clone preserves its worktree for the same Issue" {
  owner_worktree
  git clone -q "${tmp}/origin.git" "${tmp}/other"
  cd "${tmp}/other" || return 1
  bash "${oe}" worktree add 5 --start-id "${OE_TEST_SUCCESSOR}" >/dev/null

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"

  [ "${status}" -eq 4 ]
  [ -d "${tmp}/other-oe/issue-5" ]
  [ -d "${wt}" ]
}

@test "invalid start ID or argument count ends nothing" {
  owner_worktree
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" bad-id
  [ "${status}" -eq 2 ]
  run --separate-stderr bash "${oe}" end o/r 5 "${at}"
  [ "${status}" -eq 2 ]
  [ "$(end_records)" -eq 0 ]
  [ -d "${wt}" ]
}

# Prints the body of the first end record on Issue 5.
end_body() {
  jq -r '[.issues[0].comments[]? | select(.body | startswith("<!-- oe:end -->"))][0].body' "${OE_GITHUB}"
}

# Succeeds when the end record folds its fields, after the heading and the line, under the summary $1.
fields_folded() {
  [ "$(end_body | sed -n '6,10p')" = $'\n<details>\n<summary>'"$1"$'</summary>\n\n```text' ] &&
    [ "$(end_body | tail -n 3)" = $'```\n\n</details>' ]
}

@test "an Owner that exited gets an end record with a heading, one line, and its fields folded below the start ID" {
  git config --global skills.lang en
  issue_body "<!-- oe:working role=owner at=${at} session=s1 start=${start_id} -->"
  fence='```'

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" exit:0 2027-01-15T07:47:10Z claude 2027-01-15T07:05:00Z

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
  git config --global skills.lang ja
  sha=abcdef0123456789abcdef0123456789abcdef01
  issue_body "<!-- oe:working role=verifier at=${at} sha=${sha} start=${start_id} -->"

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" limit 2027-01-15T09:00:05Z claude "${at}"

  [ "${status}" -eq 0 ]
  [ "$(end_body | sed -n 3p)" = "### abcdef0のVerifierが終了しました" ]
  [ "$(end_body | sed -n 5p)" = "制限時間に達したため、ウォッチャーが停止しました。実行時間は2時間0分です。" ]
  fields_folded 詳細
  end_body | grep -qx "sha=${sha}"
  end_body | grep -qx 'ended=limit'
  end_body | grep -qx 'stopped=2027-01-15T09:00:05Z'
}

@test "an agent the watcher stopped on a signal gets an end record that names the stop instead of the exit status" {
  git config --global skills.lang en
  issue_body "<!-- oe:working role=owner at=${at} start=${start_id} -->"

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" signal 2027-01-15T08:05:00Z dsh "${at}"

  [ "${status}" -eq 0 ]
  [ "$(end_body | sed -n 3p)" = "### Owner ended" ]
  [ "$(end_body | sed -n 5p)" = "Stopped by the watcher on a signal after 1h 5m." ]
  fields_folded Fields
  end_body | grep -qx 'ended=signal'
  end_body | grep -qx 'harness=dsh'
}

@test "a start where no agent started gets an end record that says so, with no time run" {
  git config --global skills.lang en
  issue_body "<!-- oe:working role=owner at=${at} start=${start_id} -->"

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" none 2027-01-15T07:00:01Z opencode ''

  [ "${status}" -eq 0 ]
  [ "$(end_body | sed -n 3p)" = "### Owner ended" ]
  [ "$(end_body | sed -n 5p)" = "No agent started." ]
  fields_folded Fields
  end_body | grep -qx 'ended=none'
  end_body | grep -qx 'stopped=2027-01-15T07:00:01Z'
}

@test "an agent that ran under a minute shows its seconds" {
  git config --global skills.lang ja
  issue_body "<!-- oe:working role=owner at=${at} start=${start_id} -->"

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" exit:3 2027-01-15T07:00:42Z claude "${at}"

  [ "${status}" -eq 0 ]
  [ "$(end_body | sed -n 3p)" = "### Ownerが終了しました" ]
  [ "$(end_body | sed -n 5p)" = "終了ステータス3で終了しました。実行時間は42秒です。" ]
}

@test "a session ID holding a slash and an unknown harness are left out of the end record" {
  git config --global skills.lang en
  issue_body "<!-- oe:working role=owner at=${at} session=home/me start=${start_id} -->"

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" exit:0 2027-01-15T07:42:10Z unknown "${at}"

  [ "${status}" -eq 0 ]
  [ "$(end_records)" -eq 1 ]
  [ -z "$(end_body | grep -E '^(session|harness)=')" ]
  [[ "$(end_body)" != *home/me* ]]
}

@test "an invalid way of ending or launch or stop time ends nothing" {
  owner_worktree
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" crashed 2027-01-15T07:42:10Z claude "${at}"
  [ "${status}" -eq 2 ]
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" exit:0 'tomorrow' claude "${at}"
  [ "${status}" -eq 2 ]
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" exit:0 2027-01-15T07:42:10Z claude 'yesterday'
  [ "${status}" -eq 2 ]
  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" exit:0 2027-01-15T07:42:10Z claude
  [ "${status}" -eq 2 ]
  [ "$(end_records)" -eq 0 ]
  [ -d "${wt}" ]
}

@test "readiness takes the end time from an end record in the new form" {
  issue_body "<!-- oe:working role=owner at=${at} start=${start_id} -->"
  jq --arg id "${start_id}" '
    "<!-- oe:end -->\n<!-- start=\($id) -->\n### Owner ended\n\nExited with status 0 after 58m.\n\n<details>\n<summary>Fields</summary>\n\n```text\nended=exit:0\n```\n\n</details>" as $end
    | .issues[0].comments = [{by: "OWNER", at: "07:58", body: $end}]' \
    "${OE_GITHUB}" >"${tmp}/issue.json"
  mv "${tmp}/issue.json" "${OE_GITHUB}"

  OE_NOW=1799999940 run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [[ "${output}" == *$'5\twait-agent\t'* ]]
  run bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [[ "${output}" == *$'5\thold\t'*"ended at 2027-01-15T07:58:00Z"* ]]
}

@test "a reader's language that cannot be resolved still records the end, in English, and says why" {
  git config --global skills.lang fr
  owner_worktree

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" exit:0 2027-01-15T07:42:10Z claude "${at}"

  [ "${status}" -eq 0 ]
  [[ "${stderr}" == *"reader's language"* ]]
  [ "$(end_body | sed -n 3p)" = "### Owner ended" ]
  end_body | grep -qx 'ended=exit:0'
  [ ! -e "${wt}" ]
}
