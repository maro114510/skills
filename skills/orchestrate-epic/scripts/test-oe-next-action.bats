#!/usr/bin/env bats
# Compares next_action in oe-ready.jq with the next-action table in docs/design/orchestrate-epic.md on every combination of the facts it reads.
#
# - testdata/next-action-table.jq holds the table's rows, the combinations, and the reason for each one left out.
# - How issue_state turns a GitHub response into those facts is what test-oe-ready.bats covers.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

# Prints the jq program that compares the two, with the limits from oe-config.sh.
# next_action reads none of the names given an empty or fixed value here, but oe-ready.jq does not compile without them.
comparison() {
  # shellcheck source=skills/orchestrate-epic/scripts/oe-config.sh
  source "${BATS_TEST_DIRNAME}/oe-config.sh"
  marker_jq_prelude 0
  printf 'def no_checks_grace: %s; def repair_cap: %s;\n' "${no_checks_grace}" "${repair_cap}"
  printf 'def oe_bot: ""; def mark_ready: true; def verify_context: ""; def branch_prefix: ""; def permanent: ""; def pr_heads: {}; def marker_heads: {};\n'
  cat "${BATS_TEST_DIRNAME}"/{oe-records,oe-marker,oe-facts,oe-ready,testdata/next-action-table}.jq
}

@test "next_action gives the action of the table's first matching row on every combination of facts" {
  comparison >"${BATS_TEST_TMPDIR}/comparison.jq"

  run jq -nr -f "${BATS_TEST_TMPDIR}/comparison.jq"

  echo "${output}"
  echo "# ${lines[0]}" >&3
  [ "${status}" -eq 0 ]
  [[ "${output}" =~ ^compared\ [1-9][0-9]*\ combinations,\ 0\ differ$ ]]
}
