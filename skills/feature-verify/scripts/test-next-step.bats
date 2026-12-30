#!/usr/bin/env bats
# Tests for next-step.sh, in two layers.
#
# - The rules that turn GitHub's answer into a step are run as the script holds them, on many answers in one jq start.
# - The rest runs the whole script against a local repository whose origin is a bare repository on disk, with testdata/fake-gh.sh as gh.
# - testdata/states.jq builds GitHub's answers for both.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# shellcheck disable=SC2016 # the backticks are literal Markdown in the Issue bodies.

bats_require_minimum_version 1.5.0

# Builds the two trees a test copies, each with a clone in repo and its origin beside it: main holds VERIFICATION.md in guide and
# not in no-guide. The clone has not fetched main, and it names its origin by a relative path, so a copy uses its own.
setup_file() {
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_PREFIX
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
  export files="${BATS_FILE_TMPDIR}"
  mkdir "${files}/bin"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-gh.sh" "${files}/bin/gh"

  git init -q --template= -b main "${files}/work"
  cd "${files}/work" || return 1
  echo text >VERIFICATION.md
  git add .
  git commit -q -m "add the guide"
  mkdir -p "${files}/guide/github.com/o" "${files}/no-guide/github.com/o"
  git clone -q --bare --template= . "${files}/guide/github.com/o/r.git"
  git rm -q VERIFICATION.md
  git commit -q -m "remove the guide"
  git clone -q --bare --template= . "${files}/no-guide/github.com/o/r.git"
  for tree in guide no-guide; do
    git init -q --template= -b main "${files}/${tree}/repo"
    git -C "${files}/${tree}/repo" remote add origin ../github.com/o/r.git
  done
}

setup() {
  target="${BATS_TEST_DIRNAME}/next-step.sh"
  states="${BATS_TEST_DIRNAME}/testdata/states.jq"
}

# --- the rules ---

# Reads a jq list of cases from stdin and fails naming each one whose step is not the one wanted.
#
# - A case is {name, in: GitHub's answer, runs: the results given, want}.
# - want.step is the step, want.has and want.lacks are parts of the reason, and any other field of want is that part of the step:
#   texts and results of the behaviors, failed as texts, repairs, and mention.
decides() {
  local program="${BATS_TEST_TMPDIR}/program.jq"
  {
    cat "${states}"
    echo 'def decide($runs):'
    # The program next-step.sh passes to jq, from the line after its opening quote to its closing one.
    awk "/^decide='\$/ { on = 1; next } on && /^  end'\$/ { print \"  end;\"; exit } on" "${target}"
    echo 'def step: if .step == null then . else {step, reason, mention, repairs,
        texts: [.behaviors[]?.text], results: [.behaviors[]?.results | join(" ")], failed: [.failed[]?.text]} end;'
    cat
    echo '| if length == 0 then "no case was read" else .[] end | if type == "string" then . else
        .want as $want | (.runs // []) as $runs
        # Collected, so a rule that gives no answer, or two, is a wrong answer and not a case that leaves the comparison.
        | ([.in | decide($runs) | step] | if length == 1 then .[0] else {answers: length} end) as $got
        | select(
            ($want | del(.has, .lacks)) != ($got | with_entries(select(.key as $k | $want | has($k))))
            or any($want.has[]?; . as $part | $got.reason // "" | contains($part) | not)
            or any($want.lacks[]?; . as $part | $got.reason // "" | contains($part)))
        | "\(.name): \($got)" end'
  } >"${program}"
  run jq -nr -f "${program}"
  [ "${status}:${output}" = "0:" ] || {
    printf 'exit %s\n%s\n' "${status}" "${output}"
    return 1
  }
}

@test "the behaviors are the items of the list under the heading, each with its nested lines" {
  decides <<'JQ'
# Two behaviors and a Notes section, where the first behavior holds the lines of $block.
def holds($name; $block): {name: $name, in: response({body: "## Expected behavior\n\n- first\n\($block)\n- second\n\n## Notes\n\n- not a behavior"}),
  want: {step: "verify", texts: ["first\n\($block)", "second"]}};
[
  {name: "two items", in: response({blockers: [blocker(3; "COMPLETED"), blocker(4; "COMPLETED")]}),
    want: {step: "verify", texts: ["`greet Ann` prints `Hello, Ann`", "`greet` alone exits 2"]}},
  {name: "the Japanese heading", in: response({body: "## 背景\n\n- 別の話\n\n## 期待する動作\n\n- 挨拶が出る\n"}),
    want: {step: "verify", texts: ["挨拶が出る"]}},
  {name: "nested lines, a code block, a comment, and carriage returns, up to the next heading",
    in: response({body: "## Expected behavior\r\n\r\n- `greet -f names` prints:\r\n  ```\r\n  # list\r\n  - Ann\r\n  ```\r\n- second\r\n  - detail\r\n\r\n<!-- created-by: create-github-issues -->\r\n\r\n## Notes\r\n\r\n- not a behavior"}),
    want: {step: "verify", texts: ["`greet -f names` prints:\n  ```\n  # list\n  - Ann\n  ```", "second\n  - detail"]}},
  holds("a fence of the other character inside a code block"; "  ```\n  ~~~\n  ```"),
  holds("a shorter fence inside a longer code block"; "  ````\n  ```\n  ````"),
  holds("a line of code that starts and ends with three backticks, in a block"; "  ```\n  ```greet Ann```\n  ```"),
  holds("a line of code that starts and ends with three backticks, alone"; "  ```greet Ann```"),
  holds("a code block that is never closed ends at the next behavior"; "  ```\n  greet Ann"),
  holds("an unindented code block that holds a fence of the other character"; "```\n~~~\n- code\n```"),
  holds("an unindented code block that holds a shorter fence"; "````\n```\n- code\n````"),
  holds("an unindented code block that holds a line of code in three backticks"; "```\n```greet Ann```\n- code\n```"),
  holds("an unindented code block that holds a fence with a language"; "```\n```sh\n- code\n```"),
  {name: "a code block indented less than the behavior's text stands outside it, so its unindented lines stay code",
    in: response({body: "## Expected behavior\n\n1. first\n  ```\n# comment\n- code\n  ```\n2. second\n\n## Notes\n\n- not a behavior"}),
    want: {step: "verify", texts: ["first\n  ```\n# comment\n- code\n  ```", "second"]}}
]
JQ
}

@test "a subheading or text outside the list, which could hold a condition no verifier would get, stops the run" {
  decides <<'JQ'
def stops($name; $section): {name: $name, in: response({body: "## Expected behavior\n\n\($section)"}), want: {step: "stop", has: ["outside its list"]}};
[
  stops("a subheading between the items"; "- first\n\n### When offline\n\n- second"),
  stops("text before the list"; "Run `logout` first.\n\n- first"),
  stops("a paragraph between the items"; "- first\n\n**When offline**\n\n- second"),
  stops("an unindented line right after an item"; "- first\nWhen offline:\n- second"),
  stops("text after the list"; "- first\n- second\n\nAll of the above apply only when logged out."),
  stops("text after a code block that holds another fence"; "- first\n  ```\n  ~~~\n  ```\n- second\n\nAll of the above apply only when logged out.")
]
JQ
}

@test "an Issue that is closed, a child of an Epic, without a list, or blocked by work that is not done stops the run and says why" {
  decides <<'JQ'
[
  {name: "an open implementation Issue", in: response({blockers: [blocker(3; "COMPLETED"), blocker(4; "open")]}),
    want: {step: "stop", has: ["https://github.com/o/r/issues/4 is still open"], lacks: ["issues/3"]}},
  {name: "implementation Issues closed as not planned and as a duplicate", in: response({blockers: [blocker(3; "NOT_PLANNED"), blocker(4; "DUPLICATE")]}),
    want: {step: "stop", has: ["issues/3 is closed as not planned", "issues/4 is closed as duplicate"]}},
  {name: "no implementation Issue", in: response({blockers: [repair(5; "COMPLETED")]}), want: {step: "stop", has: ["no implementation Issue"]}},
  {name: "an open repair", in: response({blockers: [blocker(3; "COMPLETED"), repair(5; "open")]}),
    want: {step: "stop", has: ["issues/5 is still open"]}},
  {name: "a closed Verification Issue", in: response({state: "CLOSED"}), want: {step: "stop", has: ["is closed"]}},
  {name: "a Verification Issue closed during the run", in: response({state: "CLOSED"}), runs: ["holds,missing", "holds,missing"], want: {step: "stop"}},
  {name: "a child Issue of an Epic", in: response({parent: {url: url(1)}}), want: {step: "stop", has: ["child of https://github.com/o/r/issues/1"]}},
  {name: "a body with no list of Expected behavior", in: response({body: "## Background\n\n- something"}),
    want: {step: "stop", has: ["Expected behavior"]}}
]
JQ
}

@test "after the runs, the step is to close, run again, repair what failed twice, or ask after two merged repairs" {
  decides <<'JQ'
def exits_2: "`greet` alone exits 2";
def repairs($list): response({blockers: [blocker(3; "COMPLETED"), $list[]]});
[
  {name: "the first run saw every behavior hold", in: response({}), runs: ["holds,holds"], want: {step: "close"}},
  {name: "the first run saw one missing", in: response({}), runs: ["holds,missing"], want: {step: "verify-again", texts: []}},
  {name: "the first run could not observe one", in: response({}), runs: ["unobserved,holds"], want: {step: "verify-again", texts: []}},
  {name: "the second run saw the missing behavior hold", in: response({}), runs: ["holds,missing", "holds,holds"],
    want: {step: "close", results: ["holds holds", "missing holds"]}},
  {name: "a behavior that held first is missing in the second run", in: response({}), runs: ["holds,missing", "missing,holds"], want: {step: "close"}},
  {name: "one behavior failed twice", in: response({}), runs: ["holds,missing", "holds,missing"],
    want: {step: "repair", failed: [exits_2], repairs: []}},
  {name: "neither run observed either behavior to hold", in: response({}), runs: ["unobserved,missing", "unobserved,unobserved"],
    want: {step: "repair", failed: ["`greet Ann` prints `Hello, Ann`", exits_2]}},
  {name: "one merged repair is linked", in: repairs([repair(5; "COMPLETED")]), runs: ["holds,missing", "holds,missing"],
    want: {step: "repair", repairs: [url(5)]}},
  {name: "two merged repairs ask the repository's owner", in: repairs([repair(5; "COMPLETED"), repair(6; "COMPLETED")]),
    runs: ["holds,missing", "holds,missing"], want: {step: "ask", mention: "o", repairs: [url(5), url(6)]}},
  {name: "in an organization's repository the Issue's author is asked", runs: ["missing,holds", "missing,holds"],
    in: (repairs([repair(5; "COMPLETED"), repair(6; "COMPLETED")]) | .data.repository.owner.__typename = "Organization"),
    want: {step: "ask", mention: "writer"}},
  {name: "a repair closed as not planned and an Issue that only quotes the marker are no merged repairs", runs: ["holds,missing", "holds,missing"],
    in: response({blockers: [blocker(3; "COMPLETED"; "It writes `<!-- feature-verify:repair -->` into the body"),
      repair(5; "COMPLETED"), repair(6; "NOT_PLANNED")]}),
    want: {step: "repair"}}
]
JQ
}

# --- the whole script ---

# in_clone <tree> <change> [<open Issues>]: enters a copy of the tree, where GitHub returns the Verification Issue with the change,
# a jq object, and the open Issues, a jq list.
in_clone() {
  cp -R "${files}/$1/." "${BATS_TEST_TMPDIR}/"
  cd "${BATS_TEST_TMPDIR}/repo" || return 1
  export FAKE_GH="${BATS_TEST_TMPDIR}"
  jq -nc "$(<"${states}")"" response($2), ${3:-[]}" | {
    IFS= read -r issue
    printf '%s\n' "${issue}" >"${FAKE_GH}/issue.json"
    cat >"${FAKE_GH}/open.json"
  }
}

next_step() {
  PATH="${files}/bin:${PATH}" run --separate-stderr bash "${target}" "$@"
}

field() { jq -r "$1" <<<"${output}"; }

# refused <exit>: fails unless the last next_step exited with the code and printed no step.
refused() {
  [ "${status}:${output}" = "$1:" ] || {
    printf 'exit %s: %s\n' "${status}" "${output}"
    return 1
  }
}

@test "the behaviors are to be verified at the head of main on origin, for an Issue given by its number or its URL" {
  local commit
  in_clone guide '{}'
  commit="$(git -C ../github.com/o/r.git rev-parse main)"

  next_step 9

  [ "${status}" -eq 0 ]
  [ "$(field '"\(.step) \(.commit) \(.behaviors | length)"')" = "verify ${commit} 2" ]

  next_step https://github.com/O/r/issues/9

  [ "$(field .step)" = verify ]
}

@test "with no VERIFICATION.md on main the step is to write it, even when the clone holds an uncommitted one" {
  # An Issue opened by someone without write access is not reused.
  in_clone no-guide '{}' '[guide_issue(7; "NONE")]'
  echo draft >VERIFICATION.md

  next_step 9

  [ "$(field '"\(.step) \(.existing)"')" = "guide null" ]
}

@test "an open Issue that already writes the guide is reused" {
  in_clone no-guide '{}' '[guide_issue(7; "MEMBER")]'

  next_step 9

  [ "$(field '"\(.step) \(.existing)"')" = "guide https://github.com/o/r/issues/7" ]
}

@test "the results of both runs decide the step" {
  in_clone guide '{blockers: [blocker(3; "COMPLETED"), repair(5; "COMPLETED"), repair(6; "COMPLETED")]}'

  next_step 9 holds,missing holds,missing

  [ "${status}" -eq 0 ]
  [ "$(field '"\(.step) \(.mention) \(.failed | map(.text) | join("|"))"')" = 'ask o `greet` alone exits 2' ]
}

@test "results that do not match the behaviors and an Issue of another repository are refused" {
  in_clone guide '{}'
  next_step 9 holds
  refused 2
  next_step 9 holds,passed
  refused 2
  next_step 9 holds,missing holds
  refused 2
  next_step https://github.com/o/other/issues/9
  refused 2
}

@test "an unreadable Issue, and more blockers than one read returns, fail without a step" {
  in_clone guide '{more_blockers: 1}'
  next_step 9
  refused 1
  next_step 8
  refused 1
}
