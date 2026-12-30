#!/usr/bin/env bats
# Tests for the version log, the one line each oe command appends on the host when it exits.
#
# - The skills are installed once for the whole file, and no test writes into them. The watcher there is a stand-in, so no agent runs.
# - A test about the line and not the command runs refused, the cheapest command that leaves a line.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

load testdata/version-helpers

setup_file() {
  local dir
  dir="$(cd "${BATS_FILE_TMPDIR}" && pwd -P)"
  export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="${dir}/gitconfig"
  printf '[user]\nname = test\nemail = test@example.com\n[init]\ndefaultBranch = main\n[skills]\nlang = en\n' >"${GIT_CONFIG_GLOBAL}"
  # The skills as an install leaves them: oe's own directory and the ones it reads, side by side.
  export HOME="${dir}/home"
  export installed="${HOME}/.agents/skills"
  mkdir -p "${installed}/orchestrate-epic/scripts" "${installed}/create-pr/scripts" "${installed}/pr-owner" "${installed}/pr-verify"
  cp "${BATS_TEST_DIRNAME}"/{oe,oe-*} "${installed}/orchestrate-epic/scripts/"
  cp "${BATS_TEST_DIRNAME}/testdata/start-bin/oe-watch.sh" "${installed}/orchestrate-epic/scripts/"
  cp "${BATS_TEST_DIRNAME}/../../create-pr/scripts/lang.sh" "${installed}/create-pr/scripts/"
  echo skill | tee "${installed}/pr-owner/SKILL.md" >"${installed}/pr-verify/SKILL.md"
  mkdir "${dir}/bin"
  fake_version_commands "${dir}/bin"
  export PATH="${dir}/bin:${BATS_TEST_DIRNAME}/testdata/path:${PATH}"

  # A clone of a bare origin, which nothing here pushes to. Each test works in a copy of the clone.
  git init -q --bare --template= "${dir}/origin.git"
  git clone -q --template= "${dir}/origin.git" "${dir}/shared" 2>/dev/null
  git -C "${dir}/shared" commit -q --allow-empty -m base
  git -C "${dir}/shared" push -q origin main HEAD:refs/heads/feat/issue-5
}

setup() {
  bats_require_minimum_version 1.5.0
  tmp="$(cd "${BATS_TEST_TMPDIR}" && pwd -P)"
  export XDG_CACHE_HOME="${tmp}/cache"
  export OE_GITHUB="${tmp}/github.json"
  export OE_NOW=1800000000 # 2027-01-15 08:00 UTC
  unset OE_WORKTREE_ROOT OE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID OPENCODE_SESSION_ID
  export CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=session-1 CLAUDE_CONFIG_DIR="${tmp}/claude" FAKE_START_DIR="${tmp}"
  # Room for a loaded machine: a healthy command is never named as one that gave no answer.
  export OE_VERSION_LIMIT=60
  oe="${installed}/orchestrate-epic/scripts/oe"
  commit=1111111111111111111111111111111111111111
  export FAKE_APM_LISTING="${tmp}/listing.json"
  listing matches

  cp -R "${BATS_FILE_TMPDIR}/shared" "${tmp}/shared"
  cd "${tmp}/shared" || return 1
  log="${tmp}/shared-oe/.oe-logs/versions.log"
  at=2027-01-15T07:00:00Z
  start_id=0123456789abcdef0123456789abcdef
  printf '%s\n' '{"issues": [{"number": 5, "branch": true}]}' >"${OE_GITHUB}"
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

# Runs oe ready with an argument missing, which it refuses before any read.
refused() {
  run --separate-stderr bash "${oe}" ready o/r
}

@test "oe ready appends one line with its Epic, its actions, and the run version of a matching install, each reason cut at its first line break" {
  jq -n '{issues: [{number: 5, branch: true},
    {number: 6, branch: true, comments: [{by: "OWNER", at: "07:30", body: "<!-- oe:hold -->\nfirst line\nsecond line"}]}]}' >"${OE_GITHUB}"

  run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ "$(cut -f1,2 <<<"${output}")" = $'5\tstart-owner\n6\twait-answer' ]
  [[ "${output}" == *'first line'* ]] || false
  [ "$(log_lines)" -eq 1 ]
  [ "$(logged '[.format, .command, .status, .repo, .epic, .session, .harness, .harness_version]')" = \
    '[1,"ready",0,"o/r",1,"session-1","claude","9.8.7 (fake)"]' ]
  [ "$(logged '[.commit, .tree]')" = "[\"${commit}\",\"matches\"]" ]
  [ "$(logged '.lines[0]')" = "{\"issue\":5,\"action\":\"start-owner\",\"reason\":\"$(cut -f3 <<<"${lines[0]}")\"}" ]
  [ "$(logged '.lines[1].action')" = wait-answer ]
  [[ "$(logged '.lines[1].reason')" == *"has no answer yet:" ]] || false
  [ "$(logged '.time | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")')" = true ]
  [ "$(logged '.instructions | test("^[0-9a-f]{40}$")')" = true ]
  [ "$(logged .failed)" = "[]" ]
}

@test "oe wait appends one line when it returns and none for its polls" {
  printf '%s\n' '{"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 15, "opened": "07:10", "checks": {"test": "in_progress"}}]}]}' >"${OE_GITHUB}"
  # The second poll finds the Issue closed, which ends the wait.
  export OE_GITHUB_NEXT="${tmp}/github-next.json"
  printf '%s\n' '{"issues": [{"number": 5, "closed": true}]}' >"${OE_GITHUB_NEXT}"

  OE_WAIT_INTERVAL=0 run --separate-stderr bash "${oe}" wait o/r 1

  [ "${status}" -eq 0 ]
  [ "$(grep -c "" "${OE_GITHUB}.polls")" -eq 2 ]
  [ "$(log_lines)" -eq 1 ]
  [ "$(logged '[.command, .status, .epic, .lines, .tree]')" = '["wait",0,1,[{"issue":5,"action":"done","reason":"closed"}],"matches"]' ]
}

@test "oe start appends one line with its role, its reason cut to 200 bytes on a character boundary, and its start ID, and the commands it runs append none" {
  long="$(printf 'あ%.0s' {1..100})"
  kept="$(printf 'あ%.0s' {1..66})"

  run --separate-stderr bash "${oe}" start owner o/r 5 "${long}"

  [ "${status}" -eq 0 ]
  [ "$(log_lines)" -eq 1 ]
  [ "$(logged '[.command, .status, .issue, .role, .reason, .commit, .tree]')" = "[\"start\",0,5,\"owner\",\"${kept}\",\"${commit}\",\"matches\"]" ]
  [[ "${output}" == *" with start $(logged .start);"* ]] || false
}

@test "a start that fails after it has a start ID leaves a line with its exit status, that ID, and a null reason when it was given none, as every Verifier is" {
  jq --arg sha "$(git rev-parse origin/feat/issue-5)" '.issues[0].pull_requests = [{"number": 15, "head_sha": $sha, "opened": "07:10", "checks": {"test": "success"}}]' "${OE_GITHUB}" >"${OE_GITHUB}.new"
  mv "${OE_GITHUB}.new" "${OE_GITHUB}"

  GH_FAIL="-X PATCH" run --separate-stderr bash "${oe}" start verifier o/r 5

  [ "${status}" -eq 1 ]
  [ "$(logged '[.command, .status, .issue, .role, .reason, (.start | length), .tree]')" = '["start",1,5,"verifier",null,32,"matches"]' ]
}

@test "oe end appends one line with the start ID and how the agent ended" {
  jq --arg body "<!-- oe:working role=owner at=${at} start=${start_id} -->" '.issues[0].body = $body' "${OE_GITHUB}" >"${OE_GITHUB}.new"
  mv "${OE_GITHUB}.new" "${OE_GITHUB}"

  run --separate-stderr bash "${oe}" end o/r 5 "${at}" "${start_id}" none 2027-01-15T07:10:00Z claude ""

  [ "${status}" -eq 0 ]
  [ "$(log_lines)" -eq 1 ]
  [ "$(logged '[.command, .status, .issue, .start, .ended, .tree]')" = "[\"end\",0,5,\"${start_id}\",\"none\",\"matches\"]" ]
}

@test "oe question and oe verdict append a line with the start ID their worktree records, and the shared checkout and oe hold one with none" {
  git worktree add -q -b feat/issue-5 "${tmp}/shared-oe/issue-5" origin/feat/issue-5
  echo "${start_id}" >"${tmp}/shared/.git/worktrees/issue-5/oe-start-id"

  run --separate-stderr bash "${oe}" hold o/r 5 "a reason"
  [ "${status}" -eq 0 ]
  [ "$(logged '[.command, .status, .issue, .start, .tree]')" = '["hold",0,5,null,"matches"]' ]
  run --separate-stderr bash "${oe}" question o/r 5 --answer "Do it."
  [ "${status}" -eq 0 ]
  [ "$(logged '[.command, .status, .issue, .start]')" = '["question",0,5,null]' ]

  cd "${tmp}/shared-oe/issue-5" || return 1
  run --separate-stderr bash "${oe}" question o/r 5 <<<"What should it do?"
  [ "$(logged '[.command, .issue, .start, .tree]')" = "[\"question\",5,\"${start_id}\",\"matches\"]" ]
  [ "$(logged .status)" = "${status}" ]
  run --separate-stderr bash "${oe}" verdict o/r 5 "$(printf 'a%.0s' {1..40})" success <<<"Criterion -> [behavior] ran it"
  [ "${status}" -eq 4 ]
  [ "$(logged '[.command, .status, .issue, .start, .tree]')" = "[\"verdict\",4,5,\"${start_id}\",\"matches\"]" ]
  [ "$(log_lines)" -eq 4 ]
}

@test "a command given invalid arguments leaves a line with exit status 2 and the same stderr" {
  refused

  [ "${status}" -eq 2 ]
  [ "${stderr_lines[0]}" = "Expected <owner/repo> <epic-number>" ]
  [ "$(logged '[.command, .status, .epic, .lines]')" = '["ready",2,null,null]' ]
}

@test "a directory of the same package next to oe's own decides the tree, at any commit, and other packages and places do not" {
  while read -r content at_commit tree; do
    listing "${content}" "${at_commit}"
    refused
    [ "$(logged '[.commit, .tree]')" = "[\"${commit}\",\"${tree}\"]" ] || {
      echo "wrong tree for ${content} at ${at_commit}"
      return 1
    }
  done <<ROWS
modified ${commit} differs
missing ${commit} missing
unverifiable ${commit} not-compared
not-checked ${commit} not-compared
modified 3333333333333333333333333333333333333333 differs
ROWS
}

@test "oe's own directory is found by its resolved path when the record names it through a link, and an install record with no entry for it gives no commit" {
  ln -s "${installed}" "${tmp}/linked"
  sed "s|${installed}|${tmp}/linked|g" "${FAKE_APM_LISTING}" >"${FAKE_APM_LISTING}.new"
  mv "${FAKE_APM_LISTING}.new" "${FAKE_APM_LISTING}"
  refused
  [ "$(logged '[.commit, .tree]')" = "[\"${commit}\",\"matches\"]" ]

  printf '{"items": []}\n' >"${FAKE_APM_LISTING}"
  refused
  [ "$(logged '[.commit, .tree, .failed]')" = '[null,"no-record",[]]' ]
}

@test "a listing gets 5 seconds, and one with no answer by then is named" {
  unset OE_VERSION_LIMIT
  # Only the stand-in for the listing's limit ends early, so what a loaded machine does to the harness's version is left out.
  PATH="${BATS_TEST_DIRNAME}/testdata/version-bin:${PATH}" FAKE_LIMIT="${tmp}/limit" GH_TOKEN=x refused

  [ "$(cat "${tmp}/limit")" = 5 ]
  [ "$(logged '[.commit, .tree, .failed[0]]')" = '[null,"listing-failed",{"command":"apm list -g -f json","cause":"no answer in 5 seconds"}]' ]
}

@test "a listing that hangs is stopped at the limit, and the command still succeeds and shows nothing of it" {
  # The harness's version has the same second to answer, so only the listing is checked.
  OE_VERSION_LIMIT=1 FAKE_APM_DELAY=1000 run --separate-stderr bash "${oe}" hold o/r 5 "a reason"

  [ "${status}" -eq 0 ]
  [ "${lines[0]%%$'\t'*}" = hold ]
  [ -z "${stderr}" ]
  [ "$(logged '[.commit, .tree, .failed[0]]')" = '[null,"listing-failed",{"command":"apm list -g -f json","cause":"no answer in 1 seconds"}]' ]
}

@test "a listing that is not JSON and a version command that fails are both named" {
  echo broken >"${FAKE_APM_LISTING}"

  FAKE_VERSION_STATUS=7 refused

  [ "${#stderr_lines[@]}" -eq 2 ]
  [ "$(logged '[.tree, .harness_version, .failed]')" = \
    '["listing-failed",null,[{"command":"apm list -g -f json","cause":"unreadable output"},{"command":"claude --version","cause":"exit status 7"}]]' ]
}

@test "a log that cannot be written changes neither output nor exit status" {
  mkdir -p "${log}"

  run --separate-stderr bash "${oe}" hold o/r 5 "a reason"
  [ "${status}" -eq 0 ]
  [ "${lines[0]%%$'\t'*}" = hold ]
  [ -z "${stderr}" ]

  refused
  [ "${status}" -eq 2 ]
}

@test "the instruction hash changes with the harness's user-wide instructions" {
  refused
  before="$(logged .instructions)"
  mkdir -p "${CLAUDE_CONFIG_DIR}/rules"
  echo rule >"${CLAUDE_CONFIG_DIR}/rules/a.md"
  refused
  with_rule="$(logged .instructions)"
  refused

  [ "${before}" != "${with_rule}" ]
  [ "$(logged .instructions)" = "${with_rule}" ]
}

@test "a command killed by a signal still dies by it and leaves no line" {
  export FAKE_GH_PID="${tmp}/gh-pid"
  PATH="${BATS_TEST_DIRNAME}/testdata/version-bin:${PATH}" bash "${oe}" ready o/r 1 >/dev/null 2>&1 3>&- &
  pid=$!
  for _ in $(seq 1000); do
    [ ! -s "${FAKE_GH_PID}" ] || break
    sleep 0.02
  done
  kill -TERM "${pid}"

  wait "${pid}" || rc=$?

  # Some Bash versions end the read together with oe.
  kill "$(cat "${FAKE_GH_PID}")" 2>/dev/null || true
  [ "${rc}" -eq 143 ]
  [ "$(log_lines)" -eq 0 ]
}

@test "a command in no clone runs no listing and leaves no line" {
  cd "${tmp}" || return 1

  FAKE_APM_CALLS="${tmp}/listed" run --separate-stderr bash "${oe}" ready o/r 1

  [ "${status}" -eq 0 ]
  [ ! -e "${tmp}/listed" ]
  [ -z "$(find "${tmp}" -name versions.log)" ]
}
