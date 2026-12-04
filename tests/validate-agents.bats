#!/usr/bin/env bats
# Tests for tests/lib/agents.sh and the two scripts that share it: tests/validate-agent-portability.sh and tests/validate-apm.sh.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# So each mid-test `[[ ]]` ends in `|| false`, which fails it on every bash.

setup() {
  tests_dir="${BATS_TEST_DIRNAME}"
  # The scripts find the repository from their own location, so each test runs a copy inside a scratch repository.
  repo="${BATS_TEST_TMPDIR}/repo"
  mkdir -p "${repo}/tests" "${repo}/agents" "${repo}/skills/shared" "${BATS_TEST_TMPDIR}/bin"
  cp -R "${tests_dir}/lib" "${repo}/tests/lib"
  cp "${tests_dir}/validate-agent-portability.sh" "${tests_dir}/validate-apm.sh" "${repo}/tests/"
  # shellcheck source=lib/agents.sh source-path=SCRIPTDIR
  source "${tests_dir}/lib/agents.sh"
}

# agent <name> <frontmatter lines...>: writes agents/<name>.md with the lines between the --- fences.
agent() {
  local name="$1"
  shift
  {
    echo '---'
    printf '%s\n' "$@"
    echo '---'
    echo 'Body.'
  } >"${repo}/agents/${name}.md"
}

# fake_apm: an apm that deploys every agents/*.md of the repository it installs except the names in $APM_SKIP.
fake_apm() {
  cat >"${BATS_TEST_TMPDIR}/bin/apm" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == 'install' ]] || exit 1
mkdir -p .claude/agents
for f in "$2"/agents/*.md; do
  [[ " ${APM_SKIP:-} " == *" $(basename "${f}" .md) "* ]] || cp "${f}" .claude/agents/
done
EOF
  chmod +x "${BATS_TEST_TMPDIR}/bin/apm"
}

@test "agent_names lists each agents/*.md without its extension, in name order" {
  agent pr-verify "name: pr-verify"
  agent pr-owner "name: pr-owner"
  echo 'not an agent' >"${repo}/agents/notes.txt"
  run agent_names "${repo}/agents"
  [ "${status}" -eq 0 ]
  [ "${output}" = $'pr-owner\npr-verify' ]
}

@test "agent_names prints nothing for a directory without agents" {
  run agent_names "${repo}/agents"
  [ "${status}" -eq 0 ]
  [ -z "${output}" ]
}

@test "frontmatter_keys prints top-level keys only and stops at the closing fence" {
  agent a "name: a" "# comment" "" "description: >" "  folded text: not a key" "mode: subagent"
  echo 'outside: not a key' >>"${repo}/agents/a.md"
  run frontmatter_keys "${repo}/agents/a.md"
  [ "${status}" -eq 0 ]
  [ "${output}" = $'name\ndescription\nmode' ]
}

@test "frontmatter_keys prints nothing for a file that does not open with a fence" {
  printf 'name: a\n---\nkey: value\n---\n' >"${repo}/agents/a.md"
  run frontmatter_keys "${repo}/agents/a.md"
  [ "${status}" -eq 0 ]
  [ -z "${output}" ]
}

@test "portability passes when every agent uses only portable keys" {
  agent a "name: a" "description: x" "mode: subagent"
  run bash "${repo}/tests/validate-agent-portability.sh"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'1 agent file(s)'* ]] || false
}

@test "portability fails on a non-portable key and names the file and key" {
  agent a "name: a" "description: x" "mode: subagent"
  agent b "name: b" "tools: Read"
  run bash "${repo}/tests/validate-agent-portability.sh"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'agents/b.md: non-portable frontmatter key "tools"'* ]] || false
}

@test "apm check passes when every agents/*.md is deployed" {
  fake_apm
  agent a "name: a" "mode: subagent"
  agent stub "name: stub" "mode: subagent"
  PATH="${BATS_TEST_TMPDIR}/bin:${PATH}" run bash "${repo}/tests/validate-apm.sh" claude
  [ "${status}" -eq 0 ]
}

@test "apm check covers an agent added under agents/ without editing the script" {
  fake_apm
  agent a "name: a" "mode: subagent"
  agent stub "name: stub" "mode: subagent"
  APM_SKIP=stub PATH="${BATS_TEST_TMPDIR}/bin:${PATH}" run bash "${repo}/tests/validate-apm.sh" claude
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'[claude] stub.md was not deployed'* ]] || false
}

@test "apm check fails when the deployed copy differs from the source" {
  agent a "name: a" "mode: subagent"
  cat >"${BATS_TEST_TMPDIR}/bin/apm" <<'EOF'
#!/usr/bin/env bash
mkdir -p .claude/agents
for f in "$2"/agents/*.md; do
  { cat "${f}"; echo 'drift'; } >".claude/agents/$(basename "${f}")"
done
EOF
  chmod +x "${BATS_TEST_TMPDIR}/bin/apm"
  PATH="${BATS_TEST_TMPDIR}/bin:${PATH}" run bash "${repo}/tests/validate-apm.sh" claude
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'[claude] a.md does not match the source agent body'* ]] || false
}

@test "apm check fails when agents/ holds no agent" {
  fake_apm
  PATH="${BATS_TEST_TMPDIR}/bin:${PATH}" run bash "${repo}/tests/validate-apm.sh" claude
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'no agents/*.md'* ]] || false
}
