#!/usr/bin/env bats
# Tests for tests/github-shapes.sh, which compares the shape of the real GitHub's answers with the fake's, and for its rules in github-shapes.jq.
# No case reaches GitHub: where the script needs a real side, the fake plays it.
bats_require_minimum_version 1.5.0
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

# findings compares the answers of every example in one jq start and prints, per example, its name and its findings.
# An example holds the kind of read, the real answer, the fake answer, and the findings expected.
findings() {
  jq -r -L "${BATS_TEST_DIRNAME}" 'include "github-shapes";
    .[] | . as $e
    | [findings([{read: "r", kind: $e.kind, answers: [$e.real]}]; [{read: "r", kind: $e.kind, answers: [$e.fake]}]; $e.known // [])
        | "\(.path) \(.finding)"] as $got
    | select($got != $e.want) | "\($e.name): got \($got), want \($e.want)"'
}

@test "a changed shape is found on either side, and equal shapes and different values are not" {
  run findings <<'JSON'
[
  {"name": "equal shapes with other values", "kind": "graphql",
    "real": {"a": 1, "b": [{"c": "x"}, {"c": "y"}]}, "fake": {"a": 2, "b": [{"c": "z"}]}, "want": []},
  {"name": "GitHub renames a key", "kind": "graphql",
    "real": {"a": {"new": 1}}, "fake": {"a": {"old": 1}}, "want": [".a.new missing in the fake", ".a.old missing in GitHub"]},
  {"name": "GitHub changes a type", "kind": "graphql",
    "real": {"a": "1"}, "fake": {"a": 1}, "want": [".a string in GitHub, number in the fake"]},
  {"name": "GitHub wraps a list in an object", "kind": "graphql",
    "real": {"a": {"nodes": [1]}}, "fake": {"a": [1]},
    "want": [".a object in GitHub, array in the fake"]},
  {"name": "a key that only one kind of check has", "kind": "graphql",
    "real": [{"__typename": "CheckRun", "name": "a"}, {"__typename": "StatusContext", "context": "b"}],
    "fake": [{"__typename": "CheckRun", "name": "a", "context": "b"}, {"__typename": "StatusContext", "context": "b"}],
    "want": ["[]<CheckRun>.context missing in GitHub"]},
  {"name": "a REST answer holds more than the fake", "kind": "rest",
    "real": {"a": 1, "more": 2}, "fake": {"a": 1}, "want": []},
  {"name": "a REST answer lacks a key of the fake", "kind": "rest",
    "real": {"more": 2}, "fake": {"a": 1}, "want": [".a missing in GitHub"]}
]
JSON

  [ "${status}" -eq 0 ]
  [ -z "${output}" ] || {
    echo "${output}"
    return 1
  }
}

@test "a key that one side never filled is reported as not compared, unless it is known" {
  run findings <<'JSON'
[
  {"name": "null on one side only", "kind": "graphql",
    "real": {"a": null}, "fake": {"a": 1}, "want": [".a not compared: only null in GitHub"]},
  {"name": "null among filled ones", "kind": "graphql",
    "real": [{"a": null}, {"a": 1}], "fake": [{"a": 1}], "want": []},
  {"name": "an empty list", "kind": "graphql",
    "real": {"a": [{"b": 1}]}, "fake": {"a": []}, "want": [".a[] not compared: never filled in the fake"]},
  {"name": "null on both sides", "kind": "graphql",
    "real": {"a": null}, "fake": {"a": null}, "want": [".a not compared: only null in GitHub and the fake"]},
  {"name": "a known one", "kind": "graphql", "known": [{"read": "r", "path": ".a"}],
    "real": {"a": null}, "fake": {"a": {"b": 1}}, "want": []},
  {"name": "a known path never hides a changed type", "kind": "graphql", "known": [{"read": "r", "path": ".a"}],
    "real": {"a": "1"}, "fake": {"a": 1}, "want": [".a string in GitHub, number in the fake"]}
]
JSON

  [ "${status}" -eq 0 ]
  [ -z "${output}" ] || {
    echo "${output}"
    return 1
  }
}

@test "the sample is the newest pull request of an Issue branch whose checks GitHub still holds" {
  run jq -r -L "${BATS_TEST_DIRNAME}" 'include "github-shapes";
    # A pull request whose commits hold the checks of the kinds given, oldest first.
    def pull($number; $branch; $commits): {number: $number, headRefName: $branch, commits: {totalCount: ($commits | length + 3),
      nodes: ($commits | map({commit: {statusCheckRollup: (if . == null then null else {contexts: {nodes: map({__typename: .})}} end)}}))}};
    "CheckRun" as $run | "StatusContext" as $status | [$run, $run, $status] as $full
    | pull(9; "feat/issue-90"; [$full, $full]) as $good
    | [
      ["the newest one that fits", [$good, pull(8; "feat/issue-80"; [$full, $full])]],
      ["checks deleted from the newest", [pull(10; "feat/issue-91"; [null, null]), $good]],
      ["statuses alone deleted from the newest", [pull(10; "feat/issue-91"; [[$run, $run], [$run, $run]]), $good]],
      ["one check run on the head, which the page after it would miss", [pull(10; "feat/issue-91"; [$full, [$run, $status]]), $good]],
      ["no checks before the head", [pull(10; "feat/issue-91"; [null, $full]), $good]],
      ["one commit", [pull(10; "feat/issue-91"; [$full]), $good]],
      ["a branch of no Issue", [pull(10; "docs/a"; [$full, $full]), pull(11; "feat/issue-9-b"; [$full, $full]), $good]]
    ][] | .[0] as $name | {data: {repository: {pullRequests: {nodes: .[1]}}}}
    | [sample("feat/issue-")] as $got | select($got != ["90 9 5"]) | "\($name): \($got)"' -n

  [ "${status}" -eq 0 ]
  [ -z "${output}" ] || {
    echo "${output}"
    return 1
  }
}

# shapes runs the script with the fake in the place of the real GitHub.
shapes() {
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  ln -sf "${BATS_TEST_DIRNAME}/testdata/fake-gh-shapes.sh" "${BATS_TEST_TMPDIR}/bin/gh"
  FAKE_GH="${BATS_TEST_DIRNAME}/../skills/orchestrate-epic/scripts/testdata/fake-gh.sh" \
    PATH="${BATS_TEST_TMPDIR}/bin:${PATH}" run --separate-stderr bash "${BATS_TEST_DIRNAME}/github-shapes.sh"
}

@test "the script passes when both sides answer alike, and names the read and the path when one changes, without a value" {
  shapes
  [ "${status}" -eq 0 ]
  [ "${output}" = "The shapes of 11 reads match." ]

  SHAPES_CHANGE='if type == "object" and .number == 1303 then .node = .node_id | del(.node_id) else . end' shapes
  [ "${status}" -eq 1 ]
  [ "${output}" = $'pull_rest\t.node_id\tmissing in GitHub' ]
}

@test "a failed read exits 2 with its name and status, and prints nothing else GitHub said" {
  SHAPES_FAIL='gh: Something private (HTTP 403)' shapes

  [ "${status}" -eq 2 ]
  [ -z "${output}" ]
  [ "${stderr}" = "error: the read recent failed on real: HTTP 403" ]
}

@test "with no pull request that still holds checks, or an answer that lacks what a later read needs, it says so and exits 2" {
  SHAPES_RECENT='[]' shapes
  [ "${status}" -eq 2 ]
  [ -z "${output}" ]
  [ "${stderr}" = "error: no merged pull request among the latest 50 holds the checks and statuses to compare" ]

  SHAPES_CHANGE='if type == "object" and .number == 1303 then del(.head.sha) else . end' shapes
  [ "${status}" -eq 2 ]
  [ -z "${output}" ]
  [ "${stderr}" = "error: the read pull_rest on real holds nothing at .head.sha" ]
}
