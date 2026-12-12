#!/usr/bin/env bats
# Tests for pr-context.sh against throwaway Git repositories and a stub `gh` CLI on PATH.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# So each mid-test `[[ ]]` ends in `|| false`, which fails it on every bash.

setup() {
  target="${BATS_TEST_DIRNAME}/pr-context.sh"
  # The user's own hooks and settings must not reach the throwaway repositories, from config files or from git's environment-variable config.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
  bin="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "${bin}"
  make_stub
  n=0
  out=""
  rc=0
}

# Shows the script's output when a test fails, because bats prints nothing of a bare assertion.
teardown() {
  [ -n "${BATS_TEST_COMPLETED:-}" ] || echo "exit=${rc} output=${out}" >&3
}

# Stub state files in $STUB_DIR:
# - default: repo default branch, main when absent
# - missing: issue numbers that do not exist
# - body.<n>: issue n's body, printed after its title when the call asks for the body
# Every GraphQL-backed subcommand fails on the rate limit, so every case runs with no GraphQL points left and only REST answers.
make_stub() {
  cat >"${bin}/gh" <<'STUB'
#!/usr/bin/env bash
d="${STUB_DIR}"
case " $* " in
*" repo view "* | *" issue view "*)
  echo "GraphQL: API rate limit already exceeded for user ID 1." >&2
  exit 1
  ;;
*" api "*"repos/{owner}/{repo}/issues/"*)
  for a in "$@"; do [[ "${a}" == repos/*/issues/* ]] && n="${a##*/}"; done
  if grep -qx -- "${n}" "${d}/missing" 2>/dev/null; then
    echo "gh: Not Found (HTTP 404)" >&2
    exit 1
  fi
  echo "Title of ${n}"
  if [[ " $* " == *"body"* ]]; then
    cat "${d}/body.${n}" 2>/dev/null || echo
  fi
  ;;
*" api repos/{owner}/{repo} "*) cat "${d}/default" 2>/dev/null || echo main ;;
*) echo "unexpected gh $*" >&2 && exit 1 ;;
esac
STUB
  chmod +x "${bin}/gh"
}

g() { git -C "${clone}" -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t "$@"; }

# A bare origin whose main has one commit, cloned and checked out on branch feature.
new_repo() {
  local d
  d="$(mktemp -d "${BATS_TEST_TMPDIR}/case.XXXXXX")"
  export STUB_DIR="${d}/stub"
  mkdir -p "${STUB_DIR}"
  git init -q --bare -b main "${d}/origin.git"
  clone="${d}/clone"
  git clone -q "${d}/origin.git" "${clone}" 2>/dev/null
  g commit -q --allow-empty -m init
  g push -q origin main
  g switch -q -c feature
}

commit() { # message, [file content]
  if [[ $# -gt 1 ]]; then
    n=$((n + 1))
    printf '%s\n' "$2" >"${clone}/file${n}.txt"
    g add -A
  fi
  g commit -q --allow-empty -m "$1"
}

invoke() {
  invoke_from . "$@"
}

invoke_from() { # directory inside the clone, args...
  local dir="$1"
  shift
  rc=0
  out="$(cd "${clone}/${dir}" && PATH="${bin}:${PATH}" bash "${target}" "$@" 2>&1)" || rc=$?
}

# Lines between the exact header "== <name>" and the next "== " header.
section() {
  awk -v h="== $1" '/^== / { on = ($0 == h); next } on' <<<"${out}"
}

no_context() { ! grep -q '^== ' <<<"${out}"; }

# A local main and origin/main behind the real origin, then one commit of the branch's own.
stale_main_repo() {
  new_repo
  g switch -q main
  commit $'feat: upstream work\n\nCloses #9'
  g push -q origin main
  g switch -q feature
  g reset -q --hard origin/main
  stale="$(g rev-parse HEAD~1)"
  g update-ref refs/heads/main "${stale}"
  g update-ref refs/remotes/origin/main "${stale}"
  commit $'feat: mine\n\nCloses #5'
}

# A branch whose gh-merge-base is develop, which origin also has.
develop_repo() {
  new_repo
  g push -q origin main:develop
  g config branch.feature.gh-merge-base develop
  commit 'feat: a' a
}

# A branch of one commit with skills.lang set to $1.
lang_repo() {
  new_repo
  g config skills.lang "$1"
  commit 'feat: a' a
}

# A branch whose commit closes issue 5, with the stub's body for issue 5 holding checks a person runs.
verification_repo() {
  new_repo
  cat >"${STUB_DIR}/body.5" <<'BODY'
## Acceptance Criteria

### Verification

#### Checks a person runs
- Follow the README on a new Mac.
BODY
  commit $'feat: a\n\nCloses #5' a
}

@test "stale local and tracking main: issues come only from origin/main..HEAD" {
  stale_main_repo
  invoke
  [ "${rc}" -eq 0 ]
  [[ "$(section issues)" == $'Closes #5\tTitle of 5' ]] || false
}

@test "stale local and tracking main: commits come only from origin/main..HEAD" {
  stale_main_repo
  invoke
  [[ "$(section commits)" == *"feat: mine"* ]] || false
  [[ "$(section commits)" != *"upstream work"* ]] || false
}

@test "gh-merge-base=develop: base section says develop" {
  develop_repo
  invoke
  [ "${rc}" -eq 0 ]
  [[ "$(section base)" == "origin/develop" ]] || false
}

@test "gh-merge-base=develop: create flags say develop" {
  develop_repo
  invoke
  [[ "$(section 'create flags')" == "--base develop --draft --assignee @me" ]] || false
}

@test "gh-merge-base=develop: arguments line says develop" {
  develop_repo
  invoke
  [[ "${out}" == "Arguments: lang=ja (default), draft=yes, base=develop"* ]] || false
}

@test "base argument over gh-merge-base, ready: flags have main and no --draft" {
  develop_repo
  invoke ready base main lang en
  [ "${rc}" -eq 0 ]
  [[ "$(section 'create flags')" == "--base main --assignee @me" ]] || false
}

@test "ready base main lang en: arguments line" {
  develop_repo
  invoke ready base main lang en
  [[ "${out}" == "Arguments: lang=en (argument), draft=no, base=main"* ]] || false
}

@test "skills.lang=en and no lang argument: arguments line says en from git config" {
  lang_repo en
  invoke
  [ "${rc}" -eq 0 ]
  [[ "${out}" == "Arguments: lang=en (git config), draft=yes, base=main"* ]] || false
}

@test "lang ja with skills.lang=en: the argument wins" {
  lang_repo en
  invoke lang ja
  [ "${rc}" -eq 0 ]
  [[ "${out}" == "Arguments: lang=ja (argument), draft=yes, base=main"* ]] || false
}

@test "skills.lang=fr: exit 2 naming the key and value, no context" {
  lang_repo fr
  invoke
  [ "${rc}" -eq 2 ]
  [[ "${out}" == 'Invalid language "fr" from git config skills.lang; use ja or en.' ]] || false
  no_context
}

@test "skills.lang=fr with uncommitted changes: the language stops first, before the commit skill would run" {
  lang_repo fr
  echo dirty >"${clone}/dirty.txt"
  invoke
  [ "${rc}" -eq 2 ]
  no_context
}

@test "uncommitted changes exit 6 without context" {
  new_repo
  commit 'feat: a' a
  echo dirty >"${clone}/dirty.txt"
  invoke
  [ "${rc}" -eq 6 ]
  no_context
}

@test "on the base branch exits 4 without context" {
  new_repo
  g switch -q main
  invoke
  [ "${rc}" -eq 4 ]
  no_context
}

@test "no commits exits 5 without context" {
  new_repo
  invoke
  [ "${rc}" -eq 5 ]
  no_context
}

@test "older Closes with newer Related exits 3 with CONFLICT and no context" {
  new_repo
  commit $'feat: a\n\nCloses #5'
  commit $'fix: b\n\nRelated #5'
  invoke
  [ "${rc}" -eq 3 ]
  [[ "${out}" == *"CONFLICT #5"* ]] || false
  no_context
}

@test "CONFLICT alongside a clean Closes prints only the CONFLICT line" {
  new_repo
  commit $'feat: a\n\nCloses #5'
  commit $'fix: b\n\nRelated #5'
  commit $'feat: c\n\nCloses #7'
  invoke
  [ "${rc}" -eq 3 ]
  [[ "${out}" == "CONFLICT #5" ]] || false
}

@test "lowercase template only: exactly one template section" {
  new_repo
  mkdir -p "${clone}/.github"
  echo "lower template" >"${clone}/.github/pull_request_template.md"
  commit 'feat: template' a
  invoke
  [ "${rc}" -eq 0 ]
  [ "$(grep -c '^== template' <<<"${out}")" -eq 1 ]
}

@test "lowercase template only: printed with its exact path and content" {
  new_repo
  mkdir -p "${clone}/.github"
  echo "lower template" >"${clone}/.github/pull_request_template.md"
  commit 'feat: template' a
  invoke
  [[ "$(grep '^== template' <<<"${out}")" == "== template .github/pull_request_template.md" ]] || false
  [[ "$(section 'template .github/pull_request_template.md')" == "lower template" ]] || false
}

@test "no template: template none" {
  new_repo
  commit 'feat: a' a
  invoke
  [ "${rc}" -eq 0 ]
  [[ "$(grep '^== template' <<<"${out}")" == "== template none" ]] || false
}

@test "big lockfile and small change: full diff without the lockfile" {
  new_repo
  seq 1 2000 >"${clone}/package-lock.json"
  echo "visible change" >"${clone}/a.txt"
  g add -A
  commit 'feat: small change with a big lockfile'
  invoke
  diff_out="$(section diff)"
  [ "${rc}" -eq 0 ]
  [[ "${diff_out}" == *"+visible change"* ]] || false
  [[ "${diff_out}" != *"package-lock.json"* ]] || false
}

@test "run from a subdirectory: root lockfile still excluded from the diff" {
  new_repo
  mkdir -p "${clone}/sub"
  seq 1 2000 >"${clone}/package-lock.json"
  echo "visible change" >"${clone}/sub/a.txt"
  g add -A
  commit 'feat: small change with a big root lockfile'
  invoke_from sub
  diff_out="$(section diff)"
  [ "${rc}" -eq 0 ]
  [[ "${diff_out}" == *"+visible change"* ]] || false
  [[ "${diff_out}" != *"package-lock.json"* ]] || false
}

@test "21 files: diff omitted" {
  new_repo
  for i in $(seq 1 21); do echo "${i}" >"${clone}/f${i}.txt"; done
  g add -A
  commit 'feat: many files'
  invoke
  diff_out="$(section diff)"
  [ "${rc}" -eq 0 ]
  [[ "${diff_out}" == "omitted: 21 files"* ]] || false
  [[ "${diff_out}" != *"+++"* ]] || false
}

# A footer pointing at an issue gh cannot read stops before any context, naming gh's reason.
@test "unreadable footer issue exits 1 with ISSUE_LOOKUP_FAILED and no context" {
  new_repo
  echo 5 >"${STUB_DIR}/missing"
  commit $'feat: a\n\nCloses #5'
  invoke
  [ "${rc}" -eq 1 ]
  [[ "${out}" == "ISSUE_LOOKUP_FAILED #5: gh: Not Found (HTTP 404)" ]] || false
  no_context
}

# A valid branch name with shell metacharacters survives pasting the create flags into a shell.
@test "base with shell metacharacters: create flags parse back to the same base" {
  new_repo
  metachar_base='release;next'
  g push -q origin "main:${metachar_base}"
  commit 'feat: a' a
  invoke base "${metachar_base}"
  flags="$(section 'create flags')"
  words="$(eval "printf '%s\n' ${flags}" 2>/dev/null)"
  [ "${rc}" -eq 0 ]
  [[ "${words}" == $'--base\nrelease;next\n--draft\n--assignee\n@me' ]] || false
}

@test "base with shell metacharacters: the base line parses back to the same ref" {
  new_repo
  metachar_base='release;next'
  g push -q origin "main:${metachar_base}"
  commit 'feat: a' a
  invoke base "${metachar_base}"
  base_out="$(section base)"
  words="$(eval "printf '%s\n' ${base_out}" 2>/dev/null)"
  [ "${rc}" -eq 0 ]
  [[ "${words}" == "origin/release;next" ]] || false
}

# Labels are not read: the stub rejects any labels call, and no labels section is printed.
@test "labels: no labels call and no labels section" {
  new_repo
  commit 'feat: a' a
  invoke
  [ "${rc}" -eq 0 ]
  ! grep -q '^== labels' <<<"${out}" || false
}

# Invalid arguments exit 2 without context.
@test "invalid arguments 'ready draft' exit 2 without context" {
  new_repo
  commit 'feat: a' a
  invoke ready draft
  [ "${rc}" -eq 2 ]
  no_context
}

@test "invalid arguments 'base' exit 2 without context" {
  new_repo
  commit 'feat: a' a
  invoke base
  [ "${rc}" -eq 2 ]
  no_context
}

@test "invalid arguments 'lang fr' exit 2 without context" {
  new_repo
  commit 'feat: a' a
  invoke lang fr
  [ "${rc}" -eq 2 ]
  no_context
}

@test "invalid arguments 'bogus' exit 2 without context" {
  new_repo
  commit 'feat: a' a
  invoke bogus
  [ "${rc}" -eq 2 ]
  no_context
}

# Checks in an issue's Verification stay with the issue: no section after issues copies them out.
@test "closed issue with checks in Verification: the issues section is the last section" {
  verification_repo
  invoke
  [ "${rc}" -eq 0 ]
  [[ "$(grep '^== ' <<<"${out}" | tail -n 1)" == "== issues" ]] || false
  [[ "$(section issues)" == $'Closes #5\tTitle of 5' ]] || false
}

@test "closed issue with checks in Verification: no check text appears in the context" {
  verification_repo
  invoke
  [[ "${out}" != *"Follow the README"* ]] || false
}
