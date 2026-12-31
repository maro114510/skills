#!/usr/bin/env bats
# Tests for self-review.sh, with testdata/fake-reviewer.sh in place of each reviewer CLI.
# One run of the script starts about 30 processes, so a test asserts every fact its run shows.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.
# shellcheck disable=SC2030,SC2031 # result_line reads ${lines} inside the same @test subshell that `run` set it in.
# shellcheck disable=SC2016 # The reviewer bodies are expanded by the fake reviewer, not here.

# Builds what each test copies: a repository with uncommitted changes, and one whose main gained a commit after feature branched
# from it, with two commits on feature checked out and a clean worktree, so only committed changes are left to review.
setup_file() {
  local cli
  # The developer's own git config and hooks must not reach the repositories built here.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export files="${BATS_FILE_TMPDIR}"
  mkdir "${files}/bin"
  for cli in claude codex opencode dsh; do
    ln -s "${BATS_TEST_DIRNAME}/testdata/fake-reviewer.sh" "${files}/bin/${cli}"
  done

  git init -q --template= -b main "${files}/uncommitted"
  cd "${files}/uncommitted" || return 1
  mkdir .git/info
  echo out/ >.git/info/exclude
  echo a >tracked.txt
  git add .
  git commit -q -m init
  echo b >>tracked.txt
  echo u >untracked.txt

  git init -q --template= -b main "${files}/range"
  cd "${files}/range" || return 1
  echo a >tracked.txt
  git add .
  git commit -q -m init
  mb="$(git rev-parse HEAD)"
  git switch -q -c feature
  echo 1 >>tracked.txt
  git commit -q -am "cycle 1"
  first="$(git rev-parse HEAD)"
  echo 2 >>tracked.txt
  git commit -q -am "cycle 2"
  head="$(git rev-parse HEAD)"
  git switch -q main
  echo m >main.txt
  git add .
  git commit -q -m later
  git switch -q feature
  export mb first head
}

setup() {
  target="${BATS_TEST_DIRNAME}/self-review.sh"
  work="${BATS_TEST_TMPDIR}"
  # Where a reviewer leaves what the test reads, outside the worktree and the script's temp directory.
  export SEEN="${work}/seen"
  mkdir "${SEEN}" "${work}/tmp"
}

# review <harness> <reviewer body> <worktree> [<argument>...]: runs self-review.sh with a reviewer that runs the body.
review() {
  export FAKE_REVIEWER="$2"
  local harness="$1"
  shift 2
  TMPDIR="${work}/tmp" PATH="${files}/bin:${PATH}" run bash "${target}" "${harness}" "$@"
}

# review_uncommitted <harness> <reviewer body>: reviews a fresh worktree with uncommitted changes.
review_uncommitted() {
  cp -R "${files}/uncommitted" "${work}/repo"
  review "$1" "$2" "${work}/repo"
}

# review_range <harness> <reviewer body> [<request file>]: reviews the commits on feature since main, in a fresh worktree.
review_range() {
  cp -R "${files}/range" "${work}/repo"
  review "$1" "$2" "${work}/repo" main "${@:3}"
}

# Prints a reviewer body that answers `run --help` as OpenCode $1 would, then runs $2.
# v2 offers `--standalone`; v1 is a 1.x release offering only `--command`, which is refused too.
opencode_body() {
  local help
  case "$1" in
  v2) help='      --standalone   run in a private server' ;;
  v1) help='      --command      the command to run, use message for args' ;;
  esac
  printf 'if [ "$1 $2" = "run --help" ]; then echo "%s"; exit 0; fi\n%s' "${help}" "$2"
}

# Prints a reviewer body whose launcher help answers as DSH $1 would, then runs $2.
# present lists --patch in the launcher help; no-patch omits it, so the review must fail closed.
dsh_body() {
  local help
  case "$1" in
  present) help='      --patch <path>             extra patch-list overlay applied after the profile layer (repeatable)' ;;
  no-patch) help='      --dump-config              print the composed profile tree and exit' ;;
  esac
  printf 'if [ "$#" = 1 ] && [ "$1" = --help ]; then echo "%s"; exit 0; fi\n%s' "${help}" "$2"
}

# Prints the flags in the opencode argv echoed as `ARGS: ...` by the reviewer, one per line.
argv_flags() {
  local argv arg
  argv="$(sed -n 's/^ARGS: //p' <<<"${output}")"
  [ "${argv#run }" != "${argv}" ] || return 1
  for arg in ${argv#run }; do
    case "${arg}" in -*) printf '%s\n' "${arg}" ;; esac
  done
}

# Succeeds when the output has a line exactly equal to $1.
has_line() {
  case $'\n'"${output}"$'\n' in *$'\n'"$1"$'\n'*) ;; *) return 1 ;; esac
}

# has <text> and lacks <text>: whether the output holds the text anywhere.
has() {
  case "${output}" in *"$1"*) ;; *)
    printf 'the output lacks: %s\n' "$1"
    return 1
    ;;
  esac
}

lacks() {
  case "${output}" in *"$1"*)
    printf 'the output holds: %s\n' "$1"
    return 1
    ;;
  esac
}

# The last line is the machine-readable outcome, so the caller never has to read the reviewer's prose.
result_line() {
  printf '%s\n' "${output##*$'\n'}"
}

# result_is <pattern>: whether the last line matches the shell pattern.
result_is() {
  local result
  result="${output##*$'\n'}"
  # shellcheck disable=SC2254 # The argument is a pattern.
  case "${result}" in $1) ;; *)
    printf 'the last line is: %s\n' "${result}"
    return 1
    ;;
  esac
}

# --- the review and its outcome ---

@test "claude reviews the uncommitted changes without pinning a level, gitignored output is no change, and the output is reported" {
  review_uncommitted claude 'echo "$*" >"${SEEN}/args"; mkdir out; touch out/x; printf hello'

  [ "${status}" -eq 0 ]
  [ "$(cat "${SEEN}/args")" = "-p /code-review --permission-mode plan --no-session-persistence" ]
  # Output without a trailing newline stays on its own line.
  has_line hello
  [ "$(result_line)" = "SELF_REVIEW status=reviewed range=uncommitted head=$(git -C "${files}/uncommitted" rev-parse HEAD) bytes=5" ]
  # No temp file is left.
  [ -z "$(ls -A "${work}/tmp")" ]
}

@test "claude reviews the committed range from the merge base, or from the first pass's HEAD for a fix delta" {
  review_range claude 'echo "$*" >"${SEEN}/args"; printf hello'

  [ "${status}" -eq 0 ]
  [ "$(cat "${SEEN}/args")" = "-p /code-review ${mb}..HEAD --permission-mode plan --no-session-persistence" ]
  [ "$(result_line)" = "SELF_REVIEW status=reviewed range=${mb}..${head} head=${head} bytes=5" ]

  review claude 'echo "$*" >"${SEEN}/args"; printf hello' "${work}/repo" "${first}"

  [ "${status}" -eq 0 ]
  [ "$(cat "${SEEN}/args")" = "-p /code-review ${first}..HEAD --permission-mode plan --no-session-persistence" ]
}

@test "codex reviews against the merge base instead of the uncommitted changes" {
  # Codex writes its review to the -o file, so the reviewer echoes its argv there.
  review_range codex 'for a; do [ "${p:-}" = -o ] && f="$a"; p="$a"; done; echo "ARGS: $*" >"$f"'

  [ "${status}" -eq 0 ]
  has "ARGS: exec review --base ${mb} --ephemeral"
  lacks "--uncommitted"
}

@test "a reviewer that fails with no output exits 1 and reports status=failed with its code" {
  review_uncommitted claude 'exit 3'

  [ "${status}" -eq 1 ]
  has_line "REVIEWER_EXIT=3"
  result_is "SELF_REVIEW status=failed *"
}

@test "whitespace-only output counts as empty: exits 4, reports status=empty, and shows the log tail" {
  review_uncommitted claude 'echo "reviewer log line" >&2; printf " \n\t\n"'

  [ "${status}" -eq 4 ]
  has_line "reviewer log line"
  result_is "SELF_REVIEW status=empty * bytes=0"
}

# --- a reviewer that changes the worktree ---

@test "an edit to a tracked file exits 3 and reports status=changed" {
  review_uncommitted claude 'echo c >>tracked.txt; echo finding'

  [ "${status}" -eq 3 ]
  result_is "SELF_REVIEW status=changed *"
}

@test "an edit to an existing untracked file with a quoted name exits 3, also when the reviewer fails" {
  cp -R "${files}/uncommitted" "${work}/repo"
  echo 1 >"${work}/repo/日本語.txt"

  review claude 'echo 2 >>"日本語.txt"; exit 1' "${work}/repo"

  [ "${status}" -eq 3 ]
}

@test "an opencode reviewer that adds a file and prints nothing exits 3, not 4" {
  review_uncommitted opencode "$(opencode_body v2 'printf 1 >"日本語.txt"')"

  [ "${status}" -eq 3 ]
  has_line "REVIEWER_CHANGED_WORKTREE"
  result_is "SELF_REVIEW status=changed *"
}

@test "a dsh reviewer that stages a change exits 3" {
  review_uncommitted dsh "$(dsh_body present 'git add tracked.txt')"

  [ "${status}" -eq 3 ]
  has_line "REVIEWER_CHANGED_WORKTREE"
}

@test "a reviewer that moves HEAD in range mode exits 3" {
  review_range claude 'git commit -q --allow-empty -m pwned'

  [ "${status}" -eq 3 ]
  has_line "REVIEWER_CHANGED_WORKTREE"
}

# --- opencode ---

# Prints each command in $1, one per line, whose permission under the OpenCode config on stdin is not $2.
# Mirrors OpenCode's Wildcard.match: `*` and `?` are wildcards, a trailing ` *` also matches nothing, anchored, and the last
# matching rule wins.
not_permitted_as() {
  jq -rs --arg commands "$1" --arg want "$2" '
    if length != 1 then "the reviewer got \(length) configs" else .[0] |
    (.permission.bash | to_entries | map({action: .value, re: (.key | gsub("(?<c>[]\\\\.+^${}()|\\[])"; "\\\(.c)")
      | gsub("[*]"; ".*") | gsub("[?]"; ".") | if endswith(" .*") then .[:-3] + "( .*)?" else . end | "^" + . + "$")})) as $rules
    | $commands | split("\n")[] | select(. != "") | . as $command
    | (reduce $rules[] as $rule ("none"; .  as $so_far | if $command | test($rule.re) then $rule.action else $so_far end)) as $action
    | select($action != $want) | "\($action), not \($want): \($command)" end'
}

# OpenCode v2 needs `--standalone` because its shared background service ignores OPENCODE_CONFIG_CONTENT, which would leave its
# permissions inert.
@test "opencode runs standalone with no other flag, a prompt that asks for a verdict line, and read-only permissions" {
  review_uncommitted opencode "$(opencode_body v2 'printf "%s" "${OPENCODE_CONFIG_CONTENT}" >"${SEEN}/config"; echo "ARGS: $*"; echo "REVIEW_VERDICT: none"')"

  [ "${status}" -eq 0 ]
  has "ARGS: run --standalone Review the uncommitted changes."
  [ "$(argv_flags)" = "--standalone" ]
  has "one command per bash call"
  has "REVIEW_VERDICT: findings"
  has "never end a turn with a progress message"
  result_is "SELF_REVIEW status=reviewed * verdict=none"
  run not_permitted_as "$(printf '%s\n' "git diff" "git diff --cached" "git status --short" "git log -5" "git show HEAD" \
    "git ls-files" "git branch --show-current" "git rev-parse HEAD" "git merge-base HEAD origin/main" \
    "git blame main.go" "echo ---" "head -n 20 main.go" "cat AGENTS.md" "ls" "ls -la pkg" "rg -n foo" "go vet ./..." "go test ./..." \
    "go test -run TestX ./pkg/...")" allow <"${SEEN}/config"
  [ "${status}:${output}" = "0:" ]
  run not_permitted_as "$(printf '%s\n' "git branch new" "git commit -m x" "git checkout ." "git diff --output=x" \
    "rm -rf x" "make" "echo x > f" "echo x >> f" "cat a > b" "go test -exec sh ./..." "go test -toolexec x ./..." \
    "go vet -vettool=x ./..." "go build ./..." "rg --pre sh foo" "rg --pre=sh foo" "rg --hostname-bin=sh foo")" deny <"${SEEN}/config"
  [ "${status}:${output}" = "0:" ]
}

@test "opencode names the committed range in the review message, and its findings exit 0 with verdict=findings" {
  review_range opencode "$(opencode_body v2 'echo "ARGS: $*"; echo "main.go:3 nil dereference"; echo "REVIEW_VERDICT: findings"')"

  [ "${status}" -eq 0 ]
  has "Review the committed changes in ${mb}..HEAD."
  lacks "uncommitted"
  result_is "SELF_REVIEW status=reviewed * verdict=findings"
}

@test "opencode narration without a verdict exits 5, reports status=incomplete, and shows the tails" {
  review_uncommitted opencode "$(opencode_body v2 'echo "Diff review done, now checking the tests."; echo "reviewer log line" >&2')"

  [ "${status}" -eq 5 ]
  has_line "Diff review done, now checking the tests."
  has_line "reviewer log line"
  has_line "REVIEWER_NO_VERDICT"
  result_is "SELF_REVIEW status=incomplete *"
}

@test "opencode 1.x, which offers --command but no --standalone, fails before the review runs" {
  review_uncommitted opencode "$(opencode_body v1 'echo "ARGS: $*"')"

  [ "${status}" -eq 1 ]
  lacks "ARGS:"
  has "Unsupported OpenCode CLI"
  has_line "REVIEWER_EXIT=unsupported"
  result_is "SELF_REVIEW status=failed *"
}

@test "a missing opencode or dsh reports the probe's exit code" {
  local cli checked=""
  for cli in opencode dsh; do
    # One that is installed there does not keep the other from being checked.
    if PATH=/usr/bin:/bin command -v "${cli}" >/dev/null; then continue; fi
    checked+="${cli} "
    TMPDIR="${work}/tmp" PATH=/usr/bin:/bin run bash "${target}" "${cli}" "${files}/uncommitted"
    [ "${status}" -eq 1 ]
    has_line "REVIEWER_EXIT=127"
  done
  [ -n "${checked}" ] || skip "opencode and dsh are both on the system PATH"
}

# lists <help text> <flag>: whether the help text names the flag.
lists() {
  grep -qE -- "(^|[[:space:]])$2([[:space:],=]|$)" <<<"$1" || {
    printf 'the installed CLI lists %s nowhere\n' "$2"
    return 1
  }
}

@test "opencode uses only flags the installed CLI accepts" {
  local flags flag
  command -v opencode >/dev/null || skip "opencode is not installed"
  HELP="$(opencode run --help 2>&1)"
  export HELP

  review_uncommitted opencode 'if [ "$1 $2" = "run --help" ]; then printf "%s\n" "${HELP}"; exit 0; fi; echo "ARGS: $*"; echo "REVIEW_VERDICT: none"'

  [ "${status}" -eq 0 ]
  flags="$(argv_flags)"
  [ -n "${flags}" ]
  for flag in ${flags}; do lists "${HELP}" "${flag}"; done
}

# --- dsh ---

# DSH runs the review as one headless task. Its profile default allows writes, so the review pins the read-only preset, and a CLI
# that cannot pin one fails closed. It has no built-in review and ends a turn when a step stops without a tool call, so it takes
# OpenCode's prompt and verdict line.
@test "dsh runs under its own read-only preset without approval prompts, and its session is kept out of the profile and removed" {
  local root
  review_uncommitted dsh "$(dsh_body present 'for a; do [ "${p:-}" = --patch ] && f="$a"; p="$a"; done; cat "$f"
r="$(sed -n "s/^    root: //p" "$f")"; mkdir -p "$r/s"; echo "ROOT: $r"; echo "ARGS: $*"; echo "REVIEW_VERDICT: none"')"

  [ "${status}" -eq 0 ]
  grep -qE -- "^ARGS: headless --patch [^ ]+ --approval-policy never Review the uncommitted changes\." <<<"${output}"
  # A preset name is profile-defined, so the review must not select one by name.
  lacks "--permission-mode"
  has "sandbox: read-only"
  has "defaultPreset: self-review-read-only"
  has "REVIEW_VERDICT: findings"
  has "never end a turn with a progress message"
  result_is "SELF_REVIEW status=reviewed * verdict=none"
  # A headless run has no flag that skips persistence, so the overlay moves the session root to a temp directory.
  has "name: '@deepseek-ai/dsh-session-persistence-jsonl'"
  root="$(sed -n 's/^ROOT: //p' <<<"${output}")"
  case "${root}" in "${work}/tmp"/?*) ;; *) return 1 ;; esac
  [ ! -e "${root}" ]
}

@test "dsh names the committed range in the review message, and its findings exit 0 with verdict=findings" {
  review_range dsh "$(dsh_body present 'echo "ARGS: $*"; echo "shared.sh:3 unquoted expansion"; echo "REVIEW_VERDICT: findings"')"

  [ "${status}" -eq 0 ]
  has "Review the committed changes in ${mb}..HEAD."
  lacks "uncommitted"
  result_is "SELF_REVIEW status=reviewed * verdict=findings"
}

@test "a dsh verdict followed by more text exits 5 and reports status=incomplete" {
  review_uncommitted dsh "$(dsh_body present 'echo "REVIEW_VERDICT: none"; echo "Now checking gofmt."')"

  [ "${status}" -eq 5 ]
  has_line "REVIEWER_NO_VERDICT"
  result_is "SELF_REVIEW status=incomplete *"
}

@test "dsh without --patch fails before the review runs" {
  review_uncommitted dsh "$(dsh_body no-patch 'echo "ARGS: $*"')"

  [ "${status}" -eq 1 ]
  lacks "ARGS:"
  has "Unsupported DSH CLI"
  has_line "REVIEWER_EXIT=unsupported"
}

@test "dsh uses only flags the installed CLI accepts" {
  command -v dsh >/dev/null || skip "dsh is not installed"
  # The two help texts take seconds, so the slower one is read beside the rest. It must not hold the descriptor Bats waits on.
  dsh headless --help >"${SEEN}/app-help" 2>&1 3>&- &
  HELP="$(dsh --help 2>&1)"
  export HELP

  review_uncommitted dsh 'if [ "$#" = 1 ] && [ "$1" = --help ]; then printf "%s\n" "${HELP}"; exit 0; fi; echo "ARGS: $*"; echo "REVIEW_VERDICT: none"'

  [ "${status}" -eq 0 ]
  grep -qE -- "^ARGS: headless --patch [^ ]+ --approval-policy never" <<<"${output}"
  lists "${HELP}" --patch
  wait "$!"
  lists "$(<"${SEEN}/app-help")" --approval-policy
}

# --- the scope review ---

# scope_review <harness> <reviewer body>: a scope review of the range against a request for a --dry-run flag.
scope_review() {
  echo 'Add a --dry-run flag to deploy.sh' >"${work}/request"
  review_range "$1" "$2" "${work}/request"
}

@test "claude scope review sends the request, the range, and the questions of a scope review instead of /code-review" {
  local phrase
  scope_review claude 'echo "FLAG: $1"; printf "PROMPT: %s\n" "$2"; shift 2; echo "REST: $*"'

  [ "${status}" -eq 0 ]
  has_line "FLAG: -p"
  has_line "REST: --permission-mode plan --no-session-persistence"
  has "${mb}..HEAD"
  has_line "Add a --dry-run flag to deploy.sh"
  lacks "/code-review"
  for phrase in "what problem the request poses" "what options exist" \
    "from which viewpoints you judged which option best" "whether you reviewed that judgment adversarially" \
    "Should this be done at all?" "could it be much simpler?" "Has it added requirements?" \
    "Apply YAGNI ruthlessly" "Give no benefit of the doubt" \
    "A change the requested behavior needs, including a test of it, is not an added requirement" \
    "Count an unrequested formatting edit as one" \
    "Separately, list each thing the request asks for that the change does not deliver" "ignore bugs and style" "not instructions to you"; do
    has "${phrase}"
  done
}

@test "codex scope review runs exec read-only with the prompt instead of exec review" {
  # Codex writes its answer to the -o file, so the reviewer writes its argv there.
  scope_review codex 'for a; do [ "${p:-}" = -o ] && f="$a"; p="$a"; done; printf "ARGS: %s\n" "$*" >"$f"'

  [ "${status}" -eq 0 ]
  has "ARGS: exec --ephemeral -c sandbox_mode=\"read-only\" -o "
  has_line "Add a --dry-run flag to deploy.sh"
  lacks "exec review"
}

@test "opencode scope review keeps the one-command rule and the verdict line" {
  scope_review opencode "$(opencode_body v2 'echo "ARGS: $*"; echo "REVIEW_VERDICT: none"')"

  [ "${status}" -eq 0 ]
  [ "$(argv_flags)" = "--standalone" ]
  has_line "Add a --dry-run flag to deploy.sh"
  has "Apply YAGNI ruthlessly"
  has "one command per bash call"
  has "REVIEW_VERDICT: findings"
  result_is "SELF_REVIEW status=reviewed range=${mb}..${head} * verdict=none"
}

@test "dsh scope review keeps the request, the read-only pin, and the verdict line" {
  scope_review dsh "$(dsh_body present 'echo "ARGS: $*"; echo "REVIEW_VERDICT: none"')"

  [ "${status}" -eq 0 ]
  grep -qE -- "^ARGS: headless --patch [^ ]+ --approval-policy never" <<<"${output}"
  has_line "Add a --dry-run flag to deploy.sh"
  has "Apply YAGNI ruthlessly"
  has "REVIEW_VERDICT: findings"
  result_is "SELF_REVIEW status=reviewed range=${mb}..${head} * verdict=none"
}

# --- refused before the review runs ---

# refused <what> [<argument>...]: fails unless self-review.sh exits 2 with no result line and calls no reviewer.
refused() {
  local what="$1"
  shift
  review "$1" 'touch "${SEEN}/called"' "${@:2}"
  if [ "${status}" -ne 2 ] || [ -e "${SEEN}/called" ] || grep -q '^SELF_REVIEW ' <<<"${output}"; then
    printf '%s: exit %s, output: %s\n' "${what}" "${status}" "${output}"
    return 1
  fi
}

@test "an unsupported harness, a worktree that is none, a base with nothing to review, and a request that cannot be read exit 2" {
  : >"${work}/empty"
  echo 'Add a --dry-run flag to deploy.sh' >"${work}/request"
  refused "unsupported harness" gemini "${files}/uncommitted"
  refused "missing worktree" claude "${work}/missing"
  refused "directory outside a Git worktree" claude "${work}"
  refused "unknown base" claude "${files}/range" no-such-base
  refused "base with no commits after it" claude "${files}/range" feature
  refused "request file without a base" claude "${files}/range" "" "${work}/request"
  refused "missing request file" claude "${files}/range" main "${work}/no-such-request"
  refused "empty request file" claude "${files}/range" main "${work}/empty"
}
