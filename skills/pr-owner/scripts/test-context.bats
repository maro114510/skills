#!/usr/bin/env bats
# Tests for context.sh, in two layers.
#
# - The rules: testdata/context-cases.jq holds one case for each state the rules in context.jq tell apart.
# - The command: the other tests run it whole on the GitHub state each writes as JSON, which orchestrate-epic's testdata/fake-gh.sh answers from.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

setup() {
  bats_require_minimum_version 1.5.0
  context="${BATS_TEST_DIRNAME}/context.sh"
  oe_dir="${BATS_TEST_DIRNAME}/../../orchestrate-epic/scripts"
  export PATH="${oe_dir}/testdata/path:${PATH}"
  export OE_GITHUB="${BATS_TEST_TMPDIR}/github.json" XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache"
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  # 2027-01-15 08:00 UTC
  export OE_NOW=1800000000
  git config --global skills.bot 'example[bot]'
  git init -q --template= "${BATS_TEST_TMPDIR}/worktree"
  cd "${BATS_TEST_TMPDIR}/worktree" || return 1
}

# context_of <issue>: runs the command on the branch of that Issue.
context_of() {
  git symbolic-ref HEAD "refs/heads/feat/issue-$1"
  run --separate-stderr bash "${context}" o/r "$1"
}

@test "the rules give every state of context-cases.jq its output" {
  # shellcheck source=skills/orchestrate-epic/scripts/oe-config.sh
  source "${oe_dir}/oe-config.sh"
  {
    printf 'def oe_bot: "example"; def verify_context: "%s";\n' "${verify_context}"
    marker_jq_prelude "${OE_NOW}"
    cat "${oe_dir}"/{oe-records,oe-marker,oe-facts}.jq "${BATS_TEST_DIRNAME}/context.jq" "${BATS_TEST_DIRNAME}/testdata/context-cases.jq"
  } >"${BATS_TEST_TMPDIR}/cases.jq"

  run jq -nr -f "${BATS_TEST_TMPDIR}/cases.jq"

  echo "${output}"
  [ "${status}" -eq 0 ]
  [[ "${output}" =~ ^[1-9][0-9]*\ cases,\ 0\ differ$ ]]
}

@test "an Owner is given the answers, reviews, and threads that oe ready starts it for, and no text by an author who does not count" {
  # Each Issue has the same three signals, by the authors and at the times its name says.
  jq -n '
    def issue($n; $by; $answer; $at; $sha): {number: $n, branch: true,
      comments: [$answer + {at: $at, body: "<!-- oe:answer -->\nanswer \($n)"}],
      pull_requests: [{number: ($n * 10), opened: "07:10", checks: {test: "success"},
        reviews: [{by: $by, at: $at, body: "review \($n)"} + $sha],
        threads: [{comments: [{by: "NONE", at: "07:11", body: "stranger"}, {by: $by, at: $at, body: "thread \($n)"}]}]}]};
    {issues: [
      issue(5; "OWNER"; {by: "NONE", login: "example", type: "Bot"}; "07:30"; {}),
      issue(6; "NONE"; {by: "NONE", login: "stranger", type: "User"}; "07:30"; {}),
      issue(7; "MEMBER"; {by: "MEMBER"}; "07:05"; {sha: ("c" * 40)}),
      {number: 8, branch: true}]}' >"${OE_GITHUB}"

  run --separate-stderr bash "${oe_dir}/oe-ready.sh" o/r 1
  [ "${status}" -eq 0 ]
  ready="${output}"
  [ "$(cut -f1-3 <<<"${ready}")" = "5	start-owner	an answer since the head's push; a trusted Changes requested review; a trusted review-thread comment
6	start-verifier	checks passed on bbbbbbb
7	start-verifier	checks passed on bbbbbbb
8	start-owner	no PR yet" ]

  context_of 5
  [ "${status}" -eq 0 ]
  [ "$(jq -c '[.pr, .records[].body, (.repairs | keys[], .changes_requested[].body, (.review_threads[].comments | map(.body)))]' <<<"${output}")" = \
    '[50,"<!-- oe:answer -->\nanswer 5","changes_requested","review_threads","review 5",["thread 5"]]' ]
  context_of 6
  [ "${status}" -eq 0 ]
  [ "$(jq -c '[.pr, .records, .repairs]' <<<"${output}")" = '[60,[],{}]' ]
  # An answer from before the push stays in the context, since it is still the decision of the person.
  context_of 7
  [ "$(jq -c '[.pr, .records[].body, .repairs]' <<<"${output}")" = '[70,"<!-- oe:answer -->\nanswer 7",{}]' ]
  context_of 8
  [ "$(jq -c . <<<"${output}")" = '{"pr":null,"records":[]}' ]
}

# Issue 5 with a pull request whose repair takes every read.
repair() {
  jq -n '{issues: [{number: 5, branch: true, pull_requests: [{number: 50, opened: "07:10", older_threads: ($ARGS.named.older // 0),
    checks: {lint: "success", test: "failure"}, verdicts: ["failure"], threads: []}]}]}' "$@" >"${OE_GITHUB}"
}

@test "the log of each failed job, or that its run still goes on, follows the context, and a head with no checks has none" {
  repair
  context_of 5
  [ "${status}" -eq 0 ]
  [ "$(jq -cn 'input | [.repairs.failed_checks[].name, .repairs.failure_verdict.state]' <<<"${output}")" = '["test","failure"]' ]
  [ "$(tail -n 2 <<<"${output}")" = "== Log of the failed steps of job 2
the log of job 2" ]

  # oe ready starts an Owner at the first failed check, while other jobs of its run still go on.
  jq '.issues[0].pull_requests[0].checks.lint = "in_progress"' "${OE_GITHUB}" >next && mv next "${OE_GITHUB}"
  context_of 5
  [ "${status}" -eq 0 ]
  [ "$(tail -n 1 <<<"${output}")" = "run 1 is still in progress; logs will be available when it is complete" ]

  jq 'del(.issues[0].pull_requests[0] | .checks, .verdicts)' "${OE_GITHUB}" >next && mv next "${OE_GITHUB}"
  context_of 5
  [ "${status}" -eq 0 ]
  [ "$(jq -c .repairs <<<"${output}")" = '{}' ]
}

@test "a read that fails or is cut short exits 1 and prints nothing" {
  repair
  for call in issues/5/comments 'pulls?state=open' reviewThreads statuses activity 'pr checks' 'run view'; do
    GH_FAIL="${call}" context_of 5
    echo "${call}: ${status} ${output} ${stderr}"
    [ "${status}" -eq 1 ]
    [ -z "${output}" ]
    [ -n "${stderr}" ]
  done
  # An answer that names no pull request is no new task.
  GH_ANSWER_TO=reviewThreads GH_ANSWER=null context_of 5
  [ "${status}" -eq 1 ]
  [ -z "${output}" ]

  repair --argjson older 101
  context_of 5
  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  [[ "${stderr}" == *"more review threads than one read holds"* ]]
}

@test "a worktree on another branch exits 1" {
  echo '{"issues": [{"number": 5, "branch": true}]}' >"${OE_GITHUB}"
  git symbolic-ref HEAD refs/heads/feat/issue-6
  run --separate-stderr bash "${context}" o/r 5
  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  [[ "${stderr}" == *feat/issue-6* ]]
}
