#!/usr/bin/env bats
# Tests for pr-context.sh against throwaway Git repositories and testdata/fake-gh-context.sh as gh.
# One run starts about 40 processes, so a test asserts every fact its run shows.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

# Builds what each test copies: a clone checked out on branch feature, and beside it its bare origin with the branches main, develop,
# and release;next at the clone's one commit. The clone names its origin by a relative path, so a copy uses its own.
setup_file() {
  # The user's own hooks and settings must not reach the throwaway repositories, from config files or from git's environment-variable config.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export files="${BATS_FILE_TMPDIR}"
  mkdir -p "${files}/bin" "${files}/case/stub"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-gh-context.sh" "${files}/bin/gh"
  git init -q --template= -b main "${files}/case/clone"
  cd "${files}/case/clone" || return 1
  git commit -q --allow-empty -m init
  git branch develop
  git branch 'release;next'
  git clone -q --bare --template= . ../origin.git
  git branch -q -D develop 'release;next'
  git remote add origin ../origin.git
  git switch -q -c feature
}

setup() {
  target="${BATS_TEST_DIRNAME}/pr-context.sh"
  cp -R "${files}/case/." "${BATS_TEST_TMPDIR}/"
  export STUB_DIR="${BATS_TEST_TMPDIR}/stub"
  cd "${BATS_TEST_TMPDIR}/clone" || return 1
  out=""
  rc=0
}

# Shows the script's output when a test fails, because bats prints nothing of a bare assertion.
teardown() {
  [ -n "${BATS_TEST_COMPLETED:-}" ] || echo "exit=${rc} output=${out}" >&3
}

# commit <message> [<file>]: commits every change in the clone, after writing the file when one is named.
commit() {
  [ $# -eq 1 ] || echo a >"$2"
  git add -A
  git commit -q --allow-empty -m "$1"
}

# invoke [<argument>...]: runs the script in the current directory, into rc and out.
invoke() {
  rc=0
  out="$(PATH="${files}/bin:${PATH}" bash "${target}" "$@" 2>&1)" || rc=$?
}

# Lines between the exact header "== <name>" and the next "== " header.
section() {
  awk -v h="== $1" '/^== / { on = ($0 == h); next } on' <<<"${out}"
}

# holds <text> <part>, and lacks: whether the text holds the part.
holds() { case "$1" in *"$2"*) ;; *) return 1 ;; esac }
lacks() { ! holds "$1" "$2"; }

# stops <exit> [<argument>...]: fails unless the script exits with the code and prints no section.
stops() {
  local want="$1"
  shift
  invoke "$@"
  if [ "${rc}" -ne "${want}" ] || grep -q '^== ' <<<"${out}"; then
    printf 'with arguments [%s]: exit %s, output: %s\n' "$*" "${rc}" "${out}"
    return 1
  fi
}

# --- the context ---

@test "with a stale local and tracking main, issues and commits come only from the branch, and the issues end the context" {
  local stale
  stale="$(git rev-parse HEAD)"
  commit $'feat: upstream work\n\nCloses #9'
  git push -q origin feature:main
  git update-ref refs/remotes/origin/main "${stale}"
  # A check a person runs, in the Verification of the closed issue, stays with the issue.
  printf '## Acceptance Criteria\n\n### Verification\n\n- Follow the README on a new Mac.\n' >"${STUB_DIR}/body.5"
  commit $'feat: mine\n\nCloses #5' a.txt

  invoke

  [ "${rc}" -eq 0 ]
  [ "$(section issues)" = $'Closes #5\tTitle of 5' ]
  holds "$(section commits)" "feat: mine"
  lacks "$(section commits)" "upstream work"
  [ "$(grep '^== ' <<<"${out}")" = "== create flags
== branch
== base
== commits
== diff stat
== diff
== template none
== issues" ]
  lacks "${out}" "Follow the README"
}

@test "the base comes from gh-merge-base and the language from git config" {
  git config branch.feature.gh-merge-base develop
  git config skills.lang en
  commit 'feat: a' a.txt

  invoke

  [ "${rc}" -eq 0 ]
  [ "$(head -n 1 <<<"${out}")" = "Arguments: lang=en (git config), draft=yes, base=develop" ]
  [ "$(section base)" = origin/develop ]
  [ "$(section 'create flags')" = "--base develop --draft --assignee @me" ]
}

@test "the arguments win over gh-merge-base and git config, and ready drops --draft" {
  git config branch.feature.gh-merge-base develop
  git config skills.lang en
  commit 'feat: a' a.txt

  invoke ready base main lang ja

  [ "${rc}" -eq 0 ]
  [ "$(head -n 1 <<<"${out}")" = "Arguments: lang=ja (argument), draft=no, base=main" ]
  [ "$(section 'create flags')" = "--base main --assignee @me" ]
}

@test "a base with shell metacharacters parses back to the same base from the create flags and the base line" {
  # A valid branch name with shell metacharacters survives pasting either into a shell.
  commit 'feat: a' a.txt

  invoke base 'release;next'

  [ "${rc}" -eq 0 ]
  [ "$(head -n 1 <<<"${out}")" = "Arguments: lang=ja (default), draft=yes, base=release;next" ]
  [ "$(eval "printf '%s\n' $(section 'create flags')")" = $'--base\nrelease;next\n--draft\n--assignee\n@me' ]
  [ "$(eval "printf '%s\n' $(section base)")" = "origin/release;next" ]
}

@test "from a subdirectory, the diff leaves out a big root lockfile, and a lowercase template is printed once with its exact path" {
  mkdir .github sub
  echo "lower template" >.github/pull_request_template.md
  seq 1 2000 >package-lock.json
  echo "visible change" >sub/a.txt
  commit 'feat: small change with a big root lockfile'
  cd sub || return 1

  invoke

  [ "${rc}" -eq 0 ]
  holds "$(section diff)" "+visible change"
  lacks "$(section diff)" "package-lock.json"
  [ "$(grep '^== template' <<<"${out}")" = "== template .github/pull_request_template.md" ]
  [ "$(section 'template .github/pull_request_template.md')" = "lower template" ]
}

@test "the diff of 21 files is omitted" {
  local i
  for i in {1..21}; do echo "${i}" >"f${i}.txt"; done
  commit 'feat: many files'

  invoke

  [ "${rc}" -eq 0 ]
  case "$(section diff)" in "omitted: 21 files"*) ;; *) return 1 ;; esac
  lacks "$(section diff)" "+++"
}

# --- stops, each before any context ---

@test "invalid arguments and an invalid language exit 2, the language before uncommitted changes" {
  commit 'feat: a' a.txt
  stops 2 ready draft
  stops 2 base
  stops 2 lang fr
  stops 2 bogus
  # The language stops first, before the commit skill would run on the uncommitted changes.
  git config skills.lang fr
  echo dirty >dirty.txt
  stops 2
  [ "${out}" = 'Invalid language "fr" from git config skills.lang; use ja or en.' ]
}

@test "no commits exit 5, uncommitted changes exit 6, and the base branch exits 4" {
  stops 5
  echo dirty >dirty.txt
  stops 6
  rm dirty.txt
  git switch -q main
  stops 4
}

@test "an older Closes with a newer Related exits 3 with only its CONFLICT line" {
  commit $'feat: a\n\nCloses #5'
  commit $'fix: b\n\nRelated #5'
  commit $'feat: c\n\nCloses #7'
  stops 3
  [ "${out}" = "CONFLICT #5" ]
}

@test "a footer issue gh cannot read exits 1 with gh's reason" {
  echo 5 >"${STUB_DIR}/missing"
  commit $'feat: a\n\nCloses #5'
  stops 1
  [ "${out}" = "ISSUE_LOOKUP_FAILED #5: gh: Not Found (HTTP 404)" ]
}
