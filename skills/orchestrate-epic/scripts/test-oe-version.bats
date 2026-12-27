#!/usr/bin/env bats
# Tests for the version log, the one line each oe command appends on the host when it exits.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

load testdata/watch-helpers
load testdata/version-helpers

setup() {
  bats_require_minimum_version 1.5.0
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  export XDG_CACHE_HOME="${tmp}/cache"
  export HOME="${tmp}/home"
  export OE_GITHUB="${tmp}/github.json"
  export OE_NOW=1800000000 # 2027-01-15 08:00 UTC
  export GIT_CONFIG_GLOBAL="${tmp}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=skills.lang GIT_CONFIG_VALUE_0=en
  mkdir -p "${tmp}/bin"
  printf '#!/usr/bin/env bash\nexec bash "%s/testdata/fake-gh.sh" "$@"\n' "${BATS_TEST_DIRNAME}" >"${tmp}/bin/gh"
  chmod +x "${tmp}/bin/gh"
  export PATH="${tmp}/bin:${PATH}"
  git config --global user.name test
  git config --global user.email test@example.com
  git config --global init.defaultBranch main
  unset OE_WORKTREE_ROOT OE_SESSION_ID CODEX_THREAD_ID
  fake_harness
  fake_version_commands "${tmp}/bin"
  export CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=session-1 CLAUDE_CONFIG_DIR="${tmp}/claude"
  # Room for a loaded machine: only the test of a hanging listing needs the real limit.
  export OE_VERSION_LIMIT=60

  # The skills as an install leaves them: oe's own directory and the ones it reads, side by side.
  installed="${HOME}/.agents/skills"
  mkdir -p "${installed}/orchestrate-epic" "${installed}/create-pr"
  cp -R "${BATS_TEST_DIRNAME}" "${installed}/orchestrate-epic/scripts"
  cp -R "${BATS_TEST_DIRNAME}/../../create-pr/scripts" "${installed}/create-pr/scripts"
  for skill in pr-owner pr-verify; do
    mkdir -p "${installed}/${skill}"
    echo skill >"${installed}/${skill}/SKILL.md"
  done
  oe="${installed}/orchestrate-epic/scripts/oe"
  commit=1111111111111111111111111111111111111111
  export FAKE_APM_LISTING="${tmp}/listing.json"
  listing matches

  git init -q --bare "${tmp}/origin.git"
  git clone -q "${tmp}/origin.git" "${tmp}/seed" 2>/dev/null
  git -C "${tmp}/seed" commit -q --allow-empty -m base
  git -C "${tmp}/seed" push -q origin main HEAD:refs/heads/feat/issue-5
  git clone -q "${tmp}/origin.git" "${tmp}/shared"
  cd "${tmp}/shared" || return 1
  log="${tmp}/shared-oe/.oe-logs/versions.log"
  at=2027-01-15T07:00:00Z
  start_id=0123456789abcdef0123456789abcdef
  printf '%s\n' '{"issues": [{"number": 5, "branch": true}]}' >"${OE_GITHUB}"
}

teardown() {
  stop_watchers
}

# Writes the install manager's listing: oe's own directory matches, and create-pr next to it has content $1
# and commit $2, the installed commit by default. Another package's directory there is always modified,
# and so is create-pr's copy under another harness's directory.
listing() {
  jq -n --arg skills "${installed}" --arg other "${HOME}/.other-harness/skills" --arg content "$1" --arg commit "${2:-${commit}}" \
    --arg own_commit "${commit}" '
    def at($path; $content): {path: $path, status: "locked",
      evidence: {declared: "yes", present: (if $content == "missing" then "no" else "yes" end), content: $content}};
    def skill($name; $package; $commit; $locations): {kind: "skill", name: $name, scope: "user", locations: $locations,
      source: {layer: "apm-user", package: $package, locked: {ref: "main", commit: $commit, version: "1.2.0"}}};
    {schema_version: 1, items: [
      skill("orchestrate-epic"; "o/skills"; $own_commit; [at("\($skills)/orchestrate-epic"; "matches")]),
      skill("create-pr"; "o/skills"; $commit; [at("\($skills)/create-pr"; $content), at("\($other)/create-pr"; "modified")]),
      skill("other"; "o/other"; "2222222222222222222222222222222222222222"; [at("\($skills)/other"; "modified")]),
      {kind: "skill", name: "implement", source: {layer: "unrecorded"}, state: "found",
        locations: [{path: "\($skills)/implement", status: "untracked", evidence: {declared: "n/a", present: "yes", content: "not-checked"}}]}
    ]}' >"${FAKE_APM_LISTING}"
}

# Prints the value of jq filter $1 on the newest line of the version log.
logged() {
  tail -n 1 "${log}" | jq -cr "$1"
}

# Prints how many lines the version log holds.
log_lines() {
  if [ -f "${log}" ]; then grep -c '' "${log}"; else echo 0; fi
}

# Leaves Issue 5 with the working marker of start $start_id and its worktree.
owner_worktree() {
  jq --arg body "<!-- oe:working role=owner at=${at} start=${start_id} -->" '.issues[0].body = $body' \
    "${OE_GITHUB}" >"${OE_GITHUB}.new" && mv "${OE_GITHUB}.new" "${OE_GITHUB}"
  bash "${oe}" worktree add 5 --start-id "${start_id}" >/dev/null
}

@test "oe ready appends one line with its Epic, its actions, and the run version of a matching install" {
  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(cut -f1,2 <<<"${output}")" = $'5\tstart-owner' ]
  [ "$(log_lines)" -eq 1 ]
  [ "$(logged '[.format, .command, .status, .repo, .epic, .session, .harness, .harness_version]')" = \
    '[1,"ready",0,"o/r",1,"session-1","claude","9.8.7 (fake)"]' ]
  [ "$(logged '[.commit, .tree]')" = "[\"${commit}\",\"matches\"]" ]
  [ "$(logged .lines)" = "[{\"issue\":5,\"action\":\"start-owner\",\"reason\":\"$(cut -f3 <<<"${output}")\"}]" ]
  [ "$(logged '.time | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")')" = true ]
  [ "$(logged '.instructions | test("^[0-9a-f]{40}$")')" = true ]
  [ "$(logged .failed)" = "[]" ]
}

@test "oe wait appends one line when it returns and none for its polls" {
  bash "${oe}" hold o/r 5 "a reason" >/dev/null
  rm "${log}"
  # The second poll finds the Issue closed, which ends the wait.
  export OE_GITHUB_NEXT="${tmp}/github-next.json"
  printf "%s\n" "{\"issues\": [{\"number\": 5, \"closed\": true}]}" >"${OE_GITHUB_NEXT}"

  OE_WAIT_INTERVAL=0 run --separate-stderr bash "${oe}" wait o/r 1

  [ "${status}" -eq 0 ]
  [ "$(grep -c "" "${OE_GITHUB}.polls")" -eq 2 ]
  [ "$(log_lines)" -eq 1 ]
  [ "$(logged '[.command, .status, .epic, .lines, .tree]')" = '["wait",0,1,[{"issue":5,"action":"done","reason":"closed"}],"matches"]' ]
}

@test "oe start appends one line with its role, reason, and start ID, and the commands it runs append none" {
  FAKE_AGENT_MODE=release run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  [ "$(log_lines)" -eq 1 ]
  [ "$(logged '[.command, .status, .issue, .role, .reason, .commit, .tree]')" = "[\"start\",0,5,\"owner\",\"no PR yet\",\"${commit}\",\"matches\"]" ]
  [[ "${output}" == *" with start $(logged .start);"* ]]
}

@test "oe start's line names what was installed before the agent launched, even when the agent installs over it" {
  # The agent replaces the listing as it starts, and the listing is read a second after oe start began.
  printf '#!/usr/bin/env bash\n[[ "$*" != --version ]] || exit 0\necho "{}" >"%s"\n' "${FAKE_APM_LISTING}" >"${tmp}/bin/claude"

  FAKE_APM_DELAY=2 run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 0 ]
  [ "$(logged '[.command, .commit, .tree]')" = "[\"start\",\"${commit}\",\"matches\"]" ]
}

@test "a start given no reason, as every Verifier's is, leaves a line with a null reason" {
  jq --arg sha "$(git rev-parse origin/feat/issue-5)" '.issues[0].pull_requests = [{"number": 15, "head_sha": $sha, "opened": "07:10", "checks": {"test": "success"}}]' "${OE_GITHUB}" >"${OE_GITHUB}.new"
  mv "${OE_GITHUB}.new" "${OE_GITHUB}"

  run --separate-stderr bash "${oe}" start verifier o/r 5

  [ "${status}" -eq 0 ]
  [ "$(jq -c 'select(.command == "start") | [.status, .issue, .role, .reason, (.start | length), .tree]' "${log}")" = '[0,5,"verifier",null,32,"matches"]' ]
}

@test "a start that fails after it has a start ID leaves a line with its exit status and that ID" {
  GH_FAIL="-X PATCH" run --separate-stderr bash "${oe}" start owner o/r 5 "no PR yet"

  [ "${status}" -eq 1 ]
  [ "$(logged '[.command, .status, .issue, (.start | length)]')" = '["start",1,5,32]' ]
}

@test "oe end appends one line with the start ID and how the agent ended" {
  owner_worktree

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" none 2027-01-15T07:10:00Z claude ""

  [ "${status}" -eq 0 ]
  [ "$(log_lines)" -eq 1 ]
  [ "$(logged '[.command, .status, .issue, .start, .ended, .tree]')" = "[\"end\",0,5,\"${start_id}\",\"none\",\"matches\"]" ]
}

@test "oe question and oe verdict in an agent's worktree append a line with that worktree's start ID" {
  owner_worktree
  cd "${tmp}/shared-oe/issue-5" || return 1

  run --separate-stderr bash "${oe}" question o/r 5 <<<"What should it do?"
  [ "$(logged '[.command, .issue, .start, .tree]')" = "[\"question\",5,\"${start_id}\",\"matches\"]" ]
  [ "$(logged .status)" = "${status}" ]

  run --separate-stderr bash "${oe}" verdict o/r 5 "$(printf 'a%.0s' {1..40})" success <<<"Criterion -> [behavior] ran it"
  [ "${status}" -eq 4 ]
  [ "$(logged '[.command, .status, .issue, .start, .tree]')" = "[\"verdict\",4,5,\"${start_id}\",\"matches\"]" ]
  [ "$(log_lines)" -eq 2 ]
}

@test "oe question from the shared checkout and oe hold append a line with no start ID" {
  run --separate-stderr bash "${oe}" hold o/r 5 "a reason"
  [ "${status}" -eq 0 ]
  [ "$(logged '[.command, .status, .issue, .start, .tree]')" = '["hold",0,5,null,"matches"]' ]

  run --separate-stderr bash "${oe}" question o/r 5 --answer "Do it."
  [ "${status}" -eq 0 ]
  [ "$(logged '[.command, .status, .issue, .start]')" = '["question",0,5,null]' ]
  [ "$(log_lines)" -eq 2 ]
}

@test "a command given invalid arguments leaves a line with exit status 2 and the same stderr" {
  run --separate-stderr bash "${oe}" ready o/r

  [ "${status}" -eq 2 ]
  [ "${stderr_lines[0]}" = "Expected <owner/repo> <epic-number>" ]
  [ "$(logged '[.command, .status, .epic, .lines]')" = '["ready",2,null,null]' ]
}

@test "a directory of the same entry next to oe's own decides the tree, and other packages and places do not" {
  for case in "modified differs" "missing missing" "unverifiable not-compared" "not-checked not-compared"; do
    listing "${case% *}"
    run --separate-stderr bash "${oe}" hold o/r 5 "a reason"
    [ "${status}" -eq 0 ]
    [ "$(logged '[.commit, .tree]')" = "[\"${commit}\",\"${case#* }\"]" ]
  done
}

@test "a directory of the same package at another commit still decides the tree" {
  listing modified 3333333333333333333333333333333333333333

  run --separate-stderr bash "${oe}" hold o/r 5 "a reason"

  [ "${status}" -eq 0 ]
  [ "$(logged "[.commit, .tree]")" = "[\"${commit}\",\"differs\"]" ]
}

@test "an install record with no entry for oe's own directory gives no commit" {
  printf '{"items": []}\n' >"${FAKE_APM_LISTING}"

  run --separate-stderr bash "${oe}" hold o/r 5 "a reason"

  [ "${status}" -eq 0 ]
  [ "$(logged '[.commit, .tree, .failed]')" = '[null,"no-record",[]]' ]
}

@test "oe's own directory reached through a symbolic link is found by its resolved path" {
  ln -s "${installed}" "${tmp}/linked"
  sed "s|${installed}|${tmp}/linked|g" "${FAKE_APM_LISTING}" >"${FAKE_APM_LISTING}.new"
  mv "${FAKE_APM_LISTING}.new" "${FAKE_APM_LISTING}"

  run --separate-stderr bash "${oe}" hold o/r 5 "a reason"

  [ "$(logged '[.commit, .tree]')" = "[\"${commit}\",\"matches\"]" ]
}

@test "a listing that hangs is stopped after 5 seconds and named, and the command still succeeds" {
  began="${SECONDS}"

  unset OE_VERSION_LIMIT
  FAKE_APM_DELAY=60 run --separate-stderr bash "${oe}" hold o/r 5 "a reason"

  [ "${status}" -eq 0 ]
  [ "${lines[0]%%$'\t'*}" = hold ]
  [ -z "${stderr}" ]
  [ $((SECONDS - began)) -lt 30 ]
  [ "$(logged '[.commit, .tree, .failed]')" = '[null,"listing-failed",[{"command":"apm list -g -f json","cause":"no answer in 5 seconds"}]]' ]
}

@test "a listing that is not JSON and a version command that fails are both named" {
  echo broken >"${FAKE_APM_LISTING}"
  printf '#!/usr/bin/env bash\nexit 7\n' >"${tmp}/bin/claude"

  run --separate-stderr bash "${oe}" hold o/r 5 "a reason"

  [ "${status}" -eq 0 ]
  [ -z "${stderr}" ]
  [ "$(logged '[.tree, .harness_version, .failed]')" = \
    '["listing-failed",null,[{"command":"apm list -g -f json","cause":"unreadable output"},{"command":"claude --version","cause":"exit status 7"}]]' ]
}

@test "a log that cannot be written changes neither output nor exit status" {
  mkdir -p "${log}"

  run --separate-stderr bash "${oe}" ready o/r 1
  [ "${status}" -eq 0 ]
  [ "$(cut -f1,2 <<<"${output}")" = $'5\tstart-owner' ]
  [ -z "${stderr}" ]

  run --separate-stderr bash "${oe}" ready o/r
  [ "${status}" -eq 2 ]
}

@test "a reason is cut at its first line break and to 200 bytes on a character boundary" {
  long="$(printf 'あ%.0s' {1..100})"
  kept="$(printf 'あ%.0s' {1..66})"

  FAKE_AGENT_MODE=release run --separate-stderr bash "${oe}" start owner o/r 5 "${long}"
  [ "$(logged .reason)" = "${kept}" ]

  jq '.issues = [{"number": 6, "branch": true}]' "${OE_GITHUB}" >"${OE_GITHUB}.new" && mv "${OE_GITHUB}.new" "${OE_GITHUB}"
  bash "${oe}" hold o/r 6 $'first line\nsecond line' >/dev/null
  run --separate-stderr bash "${oe}" ready o/r 1
  [[ "${output}" == *'first line'* ]]
  [ "$(logged '.lines[0].action')" = wait-answer ]
  [[ "$(logged '.lines[0].reason')" == *"has no answer yet:" ]]
}

@test "the instruction hash changes with the harness's user-wide instructions" {
  bash "${oe}" hold o/r 5 "a reason" >/dev/null
  before="$(logged .instructions)"
  mkdir -p "${CLAUDE_CONFIG_DIR}/rules"
  echo rule >"${CLAUDE_CONFIG_DIR}/rules/a.md"
  bash "${oe}" hold o/r 5 "a reason" >/dev/null
  with_rule="$(logged .instructions)"
  bash "${oe}" hold o/r 5 "a reason" >/dev/null

  [ "${before}" != "${with_rule}" ]
  [ "$(logged .instructions)" = "${with_rule}" ]
}

@test "a command killed by a signal still dies by it and leaves no line" {
  GH_HANG="graphql" bash "${oe}" ready o/r 1 3>&- &
  pid=$!
  sleep 1
  kill -TERM "${pid}"

  wait "${pid}" || rc=$?

  [ "${rc}" -eq 143 ]
  [ "$(log_lines)" -eq 0 ]
}

@test "a command in no clone runs no listing and leaves no line" {
  cd "${tmp}" || return 1
  printf '#!/usr/bin/env bash\ntouch "%s/listed"\n' "${tmp}" >"${tmp}/bin/apm"

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ ! -e "${tmp}/listed" ]
  [ -z "$(find "${tmp}" -name versions.log)" ]
}
