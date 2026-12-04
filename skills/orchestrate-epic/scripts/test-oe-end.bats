#!/usr/bin/env bats
# The fake gh stores Issue state in JSON. A bare origin and its clones provide real Git worktrees.
# shellcheck disable=SC2292 # bats fails a mid-test [[ ]] only under bash 4.1+.

setup() {
  bats_require_minimum_version 1.5.0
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

@test "oe end records a Verifier's start and removes its detached worktree" {
  sha="$(git rev-parse HEAD)"
  issue_body "<!-- oe:working role=verifier at=${at} sha=${sha} start=${start_id} -->"
  bash "${oe}" worktree add 5 --detach --start-id "${start_id}" >/dev/null

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}"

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
