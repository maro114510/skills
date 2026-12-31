#!/usr/bin/env bats
# Tests for create-issues.sh, in two layers.
#
# - The rules: testdata/rule-cases.jq holds a case for each state that create-issues.jq tells apart, and one jq start decides them all.
# - The script: the other tests run it whole, with testdata/fake-gh.sh as gh, which keeps the Issues in a file.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# shellcheck disable=SC2016 # The backticks and the dollar signs are literal text of the Issues.

setup() {
  bats_require_minimum_version 1.5.0
  scripts="${BATS_TEST_DIRNAME}"
  export FAKE_GH="${BATS_TEST_TMPDIR}"
  mkdir "${BATS_TEST_TMPDIR}/bin"
  ln -s "${scripts}/testdata/fake-gh.sh" "${BATS_TEST_TMPDIR}/bin/gh"
  export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
  unset FAIL_CREATE ERROR_AFTER KILL_AFTER FAIL_CALLS
  cd "${BATS_TEST_TMPDIR}" || return 1
}

# plan: reads a jq list of Issues, each with its body, and writes plan.json and the body files.
plan() {
  jq -n "$(cat)" >issues.in
  jq '{issues: [.[] | {body_file: "\(.id).md"} + del(.body)]}' issues.in >plan.json
  local id
  for id in $(jq -r '.[].id' issues.in); do
    jq -j --arg id "${id}" '.[] | select(.id == $id).body' issues.in >"${id}.md"
  done
}

create() {
  run --separate-stderr bash "${scripts}/create-issues.sh" o/r plan.json
  printf 'exit %s\n%s\n%s\n' "${status}" "${output}" "${stderr}"
}

# github <filter>: prints what the filter gives for the Issues on the fake GitHub.
github() {
  jq -r "$1" issues.json
}

@test "the rules decide every case as listed" {
  {
    cat "${scripts}/create-issues.jq" "${scripts}/testdata/rule-cases.jq"
    echo '| if length == 0 then "no case was read" else .[] | select(.got != .want) end'
  } >program.jq
  run jq -n -f program.jq
  echo "${output}"
  [ "${status}" -eq 0 ]
  [ -z "${output}" ]
}

@test "an Epic with dependent children is created in order, with its relations and numbers, and every text as written" {
  plan <<'JQ'
[{id: "P1", title: "Check on a device", blocked_by: ["T3.1", "T2"], body: "p"},
 {id: "T3.2", title: "Second part", blocked_by: ["T3.1"], body: "t3.2"},
 {id: "T3.1", title: "First part", body: "t3.1"},
 {id: "T3", title: "Parts", body: "{{T3.1}} and {{T3.2}} after {{T3.1}}\n"},
 {id: "T2", title: "Later", blocked_by: ["T1"], body: "t2"},
 {id: "T1", title: "fix: `touch ran` $(touch ran) \"it's\" \\n", body: "EOF\ntouch ran\n`touch ran` $(touch ran)\n\n"},
 {id: "Epic", title: "All", body: "{{T1}} {{T2}} {{T3}}\n"}]
JQ
  create
  [ "${status}" -eq 0 ]
  [ ! -e ran ]
  [ "$(github '.[] | "\(.number) \(.parent) \(.blocked_by) \(.title)"')" = '101 null [] All
102 101 [] Parts
103 101 [] fix: `touch ran` $(touch ran) "it'"'"'s" \n
104 101 [103] Later
105 102 [] First part
106 102 [105] Second part
107 null [104,105] Check on a device' ]
  [ "$(github '.[0].body, .[1].body')" = '#103 #104 #102

#105 and #106 after #105' ]
  [ "$(jq '.[2].body' issues.json)" = "$(jq '.[] | select(.id == "T1").body' issues.in)" ]
  [ "${lines[2]}" = $'created\tT1\t#103\tfix: `touch ran` $(touch ran) "it\'s" \\n\thttps://github.com/o/r/issues/103' ]
  [ "${#lines[@]}" -eq 7 ]
}

@test "a failed create leaves out its children and its relations, reports each, and creates the rest" {
  plan <<'JQ'
[{id: "Epic", title: "All", body: "{{T1}} {{T2}}"},
 {id: "T1", title: "Parts", body: "{{T1.1}}"},
 {id: "T1.1", title: "First part", body: "t1.1"},
 {id: "T2", title: "Later", blocked_by: ["T1"], body: "t2"},
 {id: "P1", title: "Check on a device", blocked_by: ["T1.1", "T2"], body: "p"}]
JQ
  FAIL_CREATE=Parts create
  [ "${status}" -eq 1 ]
  [ "${output}" = $'created\tEpic\t#101\tAll\thttps://github.com/o/r/issues/101
failed\tT1\tParts\tHTTP 422: Validation Failed
created\tT2\t#102\tLater\thttps://github.com/o/r/issues/102
dropped\tT2\t#102\tT1
failed\tT1.1\tFirst part\tT1 was not created: Parts
created\tP1\t#103\tCheck on a device\thttps://github.com/o/r/issues/103
dropped\tP1\t#103\tT1.1' ]
  [ "$(github '.[] | "\(.parent) \(.blocked_by) \(.body)"')" = 'null [] (creation failed) #102
101 [] t2
null [102] p' ]
}

@test "a server error after the Issue was created leads to no duplicate, and its missing relation is reported until it is repaired" {
  plan <<'JQ'
[{id: "Epic", title: "All", body: "{{T1}} {{T2}} {{T3}}"},
 {id: "T1", title: "First", body: "t1"}, {id: "T2", title: "First again", body: "t2"}, {id: "T3", title: "First", body: "t3"}]
JQ
  ERROR_AFTER=First create
  [ "${status}" -eq 1 ]
  [ "$(github '.[] | "\(.title): \(.body)"')" = $'All: #102 #103 #104\nFirst: t1\nFirst again: t2\nFirst: t3' ]
  [ "${lines[1]}" = $'created\tT1\t#102\tFirst\thttps://github.com/o/r/issues/102' ]
  [ "${lines[3]}" = $'created\tT3\t#104\tFirst\thttps://github.com/o/r/issues/104' ]
  [ "${lines[4]}" = $'mismatch\tEpic\t#101\tI_101 lacks the sub-issue #102' ]
  [ "${lines[5]}" = $'mismatch\tEpic\t#101\tI_101 lacks the sub-issue #104' ]
  [ "${#lines[@]}" -eq 6 ]

  jq 'map(.parent = if .number == 101 then null else 101 end)' issues.json >repaired.json
  cp repaired.json issues.json
  create
  [ "${status}" -eq 0 ]
  cmp repaired.json issues.json
}

@test "a body that could not be saved and a relation that could not be read are reported" {
  plan <<<'[{id: "Epic", title: "All", body: "{{T1}}"}, {id: "T1", title: "First", body: "t1"}]'
  FAIL_CALLS=$'issue edit\napi graphql' create
  [ "${status}" -eq 1 ]
  [ "${#lines[@]}" -eq 4 ]
  [ "${lines[2]}" = $'unsaved\tEpic\t#101\tHTTP 500: issue edit' ]
  [ "${lines[3]}" = $'mismatch\tEpic\t#101\tcould not be read: HTTP 500: api graphql' ]
}

@test "a run that ended during a create resumes without a duplicate, and stops when the title does not tell" {
  plan <<<'[{id: "T1", title: "First", body: "t1"}, {id: "T2", title: "Second", blocked_by: ["T1"], body: "t2"}]'
  KILL_AFTER=First run bash -c 'export SCRIPT_PID=$$; exec bash "$1" o/r plan.json' _ "${scripts}/create-issues.sh"
  [ "${status}" -eq 137 ]
  jq '. + [.[0]]' issues.json >twice.json
  mv issues.json once.json

  cp twice.json issues.json
  create
  [ "${status}" -eq 1 ]
  [ "${stderr}" = "create-issues: cannot tell whether T1 was created, because not exactly one Issue has its title" ]
  cmp twice.json issues.json

  mv once.json issues.json
  create
  [ "${status}" -eq 0 ]
  [ "$(github '.[] | "\(.number) \(.title) \(.blocked_by)"')" = $'101 First []\n102 Second [101]' ]
}

@test "a failed check or an unreadable plan or body creates nothing and exits 2" {
  plan <<<'[{id: "T1", title: "First", body: "t1"}, {id: "T2", title: "Second", body: "{{T1}}"}]'
  create
  [ "${status}" -eq 2 ]
  [ "${stderr}" = $'create-issues: nothing was created:\nT2: its body holds tokens that are not its children: T1' ]
  rm T2.md
  create
  [ "${status}" -eq 2 ]
  echo '{' >plan.json
  create
  [ "${status}" -eq 2 ]
  run bash "${scripts}/create-issues.sh" plan.json
  [ "${status}" -eq 2 ]
  [ ! -e issues.json ]
}
