# shellcheck shell=bash
# Helpers for the tests of the commands that write records on an Issue: oe question, oe hold, and oe verdict.
#
# - Each test writes the GitHub state it needs as JSON. testdata/path/gh stands in for gh, answers every read from that state, and applies every write to it.
# - Every comment oe writes is by the OWNER at 08:00.
# - One state holds several Issues, so cases that need no state of their own share one read of it, each on its own Issue.

# Prepares the environment of a test: the fake gh, the clock at 08:00, no git config but the test's, the reader's language en, and no session.
records_setup() {
  bats_require_minimum_version 1.5.0
  # shellcheck disable=SC2034 # The tests that source this file run it.
  oe="${BATS_TEST_DIRNAME}/oe"
  # Outside any clone, so no line reaches the version log of the clone the suite runs from.
  cd "${BATS_TEST_TMPDIR}" || return 1
  export PATH="${BATS_TEST_DIRNAME}/testdata/path:${PATH}"
  export OE_GITHUB="${BATS_TEST_TMPDIR}/github.json"
  # oe ready keeps its cache here, so the cache never outlives a test.
  export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache" OE_STATE_DIR="${BATS_TEST_TMPDIR}/state"
  # 2027-01-15 08:00 UTC
  export OE_NOW=1800000000
  export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  reader en
  # The harness running the tests sets its own session variables, which each test that needs one sets itself.
  unset OE_WORKTREE_ROOT OE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID DSH_SESSION_ID OPENCODE_SESSION_ID CLAUDECODE
}

# Sets the reader's language to $1 through git config skills.lang.
reader() {
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=skills.lang GIT_CONFIG_VALUE_0="$1"
}

# Saves the GitHub state from stdin.
github() {
  cat >"${OE_GITHUB}"
}

# Prints how many comments Issue $1 has.
comment_count() {
  jq --argjson n "$1" '.issues[] | select(.number == $n) | .comments // [] | length' "${OE_GITHUB}"
}

# Prints the body of the newest comment on Issue $1.
last_comment() {
  jq -r --argjson n "$1" '.issues[] | select(.number == $n) | .comments | last | .body' "${OE_GITHUB}"
}

# Prints the body of Issue $1.
issue_body() {
  jq -r --argjson n "$1" '.issues[] | select(.number == $n) | .body // ""' "${OE_GITHUB}"
}

# Succeeds when the text $1 holds the text $2, and shows the first otherwise.
holds() {
  [ "$1" != "${1#*"$2"}" ] || {
    printf 'not found: %s\nin: %s\n' "$2" "$1"
    return 1
  }
}
