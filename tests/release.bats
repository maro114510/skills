#!/usr/bin/env bats
# Tests for the release path: `make release` in a sandbox clone with a bare origin, and the guards, notes, and next version
# of .github/scripts/release.sh, which .github/workflows/release.yml runs, against a sandbox repository.
# shellcheck disable=SC2030,SC2031 # output_has and output_lacks read ${output} inside the same @test subshell that `run` set it in.
# shellcheck disable=SC2292 # bats fails a test on a mid-test `[[ ]]` only under bash 4.1+; `[ ]` works on every bash.

bats_require_minimum_version 1.5.0

# The Release flow sandbox is made once. Each case works on a copy of the sandbox, so none sees another's changes.
setup_file() {
  # A person's own git config never reaches a sandbox: a hook in it would run on every commit.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  root="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
  stub_gh
  build_flow_sandbox
}

setup() {
  root="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
  origin="${BATS_TEST_TMPDIR}/origin.git"
  repo="${BATS_TEST_TMPDIR}/repo"
  releases="${BATS_TEST_TMPDIR}/releases.json"
  export STUB_RELEASES="${releases}"
}

# stub_gh puts the fake gh of testdata/fake-gh-releases.sh on PATH, so no test reaches the real one.
# It is a link to one tracked file, because macOS scans each new executable before its first run.
stub_gh() {
  mkdir "${BATS_FILE_TMPDIR}/bin"
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-gh-releases.sh" "${BATS_FILE_TMPDIR}/bin/gh"
  export PATH="${BATS_FILE_TMPDIR}/bin:${PATH}"
}

# github_has_published makes the tags given the only GitHub Releases, each one published.
github_has_published() {
  jq -n '$ARGS.positional | map({tagName: ., isDraft: false, isPrerelease: false})' --args "$@" >"${releases}"
}

# Release flow sandbox. main holds the legacy tag v1.2.0, which is its own Run commit, then the Run commit $run and
# one commit after it, all pushed to a bare $origin. GitHub has v1.2.0 published. Releases are cut on a branch from a Run commit.
build_flow_sandbox() {
  local origin="${BATS_FILE_TMPDIR}/flow/origin.git" repo="${BATS_FILE_TMPDIR}/flow/repo"
  git init -q --bare -b main --template= "${origin}"
  git init -q -b main --template= "${repo}"
  cd "${repo}" || return 1
  git config user.name release
  git config user.email release@example.invalid
  mkdir .claude-plugin
  printf '{"name":"skills","version":"1.2.0"}\n' >.claude-plugin/plugin.json
  printf '{"name":"m","version":"1.2.0","plugins":[{"name":"skills","source":{"source":"github","repo":"o/r","ref":"v1.2.0"}}]}\n' \
    >.claude-plugin/marketplace.json
  printf 'npx skills add o/r#v1.2.0\napm install o/r#^1.0.0\nplain text\n' >README.md
  cp "${root}/cliff.toml" cliff.toml
  git add -A
  git commit -q -m "feat: before the previous release"
  echo base >file
  git add file
  git commit -q -m "chore: release v1.2.0"
  git tag -a v1.2.0 -m v1.2.0
  commit_on_main "feat: first run" first
  commit_on_main "fix: after the run" second
  git remote add origin "${origin}"
  git push -q origin main v1.2.0
  git fetch -q origin
}

# flow_sandbox gives the case its own copy of that sandbox, whose origin is the copied one, and enters it.
flow_sandbox() {
  cp -R "${BATS_FILE_TMPDIR}/flow/." "${BATS_TEST_TMPDIR}/"
  cd "${repo}" || return 1
  git remote set-url origin "${origin}"
  run="$(git rev-parse HEAD^)"
  github_has_published v1.2.0
}

commit_on_main() {
  echo "$2" >"$2"
  git add "$2"
  git commit -q -m "$1"
}

# bump_release starts a Release branch at $1 and rewrites every field the Bump commit sets for version $2.
# The APM range names major version $3.
bump_release() {
  git checkout -q -b "release-$2" "$1"
  local v="$2" major="$3" tag="v$2"
  jq --arg v "${v}" '.version = $v' .claude-plugin/plugin.json >p.tmp && mv p.tmp .claude-plugin/plugin.json
  jq --arg v "${v}" --arg t "${tag}" '.version = $v | .plugins[0].source.ref = $t' .claude-plugin/marketplace.json \
    >m.tmp && mv m.tmp .claude-plugin/marketplace.json
  sed -E -i.bak "s/#v[0-9]+\.[0-9]+\.[0-9]+/#${tag}/; s/#\^[0-9]+\.0\.0/#^${major}.0.0/" README.md
  rm -f README.md.bak
}

# commit_tag commits what the Bump commit changed and tags it as v$1.
commit_tag() {
  git add -A
  git commit -q -m "chore: release v$1"
  git tag -a "v$1" -m "v$1"
}

# cut makes a valid Release v$2 from $1 with the APM range of major version $3.
cut() {
  bump_release "$1" "$2" "$3"
  commit_tag "$2"
}

# output_has and output_lacks fail by returning, because a failed [[ ]] in the middle of a test passes under bash 3.2.
output_has() {
  case "${output}" in
  *"$1"*) ;;
  *)
    echo "output lacks: $1"
    return 1
    ;;
  esac
}

output_lacks() {
  case "${output}" in
  *"$1"*)
    echo "output has: $1"
    return 1
    ;;
  esac
}

release_guard() {
  bash "${root}/.github/scripts/release.sh" guard "$@"
}

# refuses <reason> <command>...: fails unless the command exits 1 and says the reason.
refuses() {
  local reason="$1"
  shift
  run "$@"
  [ "${status}" -eq 1 ] || {
    echo "exits ${status}: $*"
    return 1
  }
  output_has "${reason}"
}

@test "guard refuses a tag that names no version above the previous release, or no Bump commit" {
  flow_sandbox
  cut "${run}" 1.3.0 1
  git tag -a v1.1.9 -m v1.1.9
  git tag -a v1.3.0-rc1 -m v1.3.0-rc1
  git checkout -q main
  git merge -q --no-ff -m "chore: release v1.4.0" release-1.3.0
  git tag -a v1.4.0 -m v1.4.0

  refuses "not above" release_guard v1.1.9 v1.2.0
  refuses "not v<major>.<minor>.<patch>" release_guard v1.3.0-rc1 v1.2.0
  refuses "one parent" release_guard v1.4.0 v1.2.0
}

@test "guard takes only a Run commit that main reaches and that descends from the previous release's Run commit" {
  flow_sandbox
  cut "${run}" 1.3.0 1
  run release_guard v1.3.0 v1.2.0
  [ "${status}" -eq 0 ]

  cut "$(git rev-parse "${run}^")" 1.4.0 1
  refuses "does not descend from the previous release's Run commit" release_guard v1.4.0 v1.3.0

  git checkout -q -b side "${run}"
  commit_on_main "feat: side only" side
  cut "$(git rev-parse HEAD)" 1.5.0 1
  refuses "not reachable from origin/main" release_guard v1.5.0 v1.2.0

  git checkout -q main
  commit_on_main "feat: second run" third
  git push -q origin main v1.3.0
  git fetch -q origin
  cut "$(git rev-parse HEAD)" 1.6.0 1
  run release_guard v1.6.0 v1.3.0
  [ "${status}" -eq 0 ]
}

# refuses_bump runs the guard on the valid Bump commit ${bump} amended by the command $1, and fails unless it refuses with $2.
# Each call starts from ${bump} again, so no change reaches the next one.
refuses_bump() {
  git checkout -q -f --detach "${bump}"
  eval "$1"
  git commit -q -a --amend -C HEAD
  git tag -f -a v1.3.0 -m v1.3.0 >/dev/null
  refuses "$2" release_guard v1.3.0 v1.2.0 || {
    echo "after: $1"
    return 1
  }
}

# set_field applies the jq filter $2 to the manifest .claude-plugin/$1.json.
set_field() {
  jq "$2" ".claude-plugin/$1.json" >"${BATS_TEST_TMPDIR}/field.json" && cp "${BATS_TEST_TMPDIR}/field.json" ".claude-plugin/$1.json"
}

@test "guard refuses a Bump commit that changes anything but the version fields, or sets one of them wrong" {
  flow_sandbox
  cut "${run}" 1.3.0 1
  bump="$(git rev-parse HEAD)"

  refuses_bump 'echo changed >file' "changes file, which a Bump commit may not"
  refuses_bump "set_field plugin '.name = \"renamed\"'" ".claude-plugin/plugin.json changes more than the version"
  refuses_bump "set_field marketplace '.plugins[0].name = \"renamed\"'" ".claude-plugin/marketplace.json changes more than the version"
  refuses_bump 'echo "added line" >>README.md' "README.md changes more than"

  refuses_bump "set_field plugin '.version = \"1.3.1\"'" ".claude-plugin/plugin.json has version 1.3.1, expected 1.3.0"
  refuses_bump "set_field marketplace '.version = \"1.2.0\"'" ".claude-plugin/marketplace.json has version 1.2.0, expected 1.3.0"
  refuses_bump "set_field marketplace '.plugins[0].source.ref = \"v1.2.0\"'" "ref v1.2.0, expected v1.3.0"
  refuses_bump 'sed -i.bak s/#v1.3.0/#v1.2.0/ README.md' "README.md names #v1.2.0, expected #v1.3.0"
}

@test "guard refuses a Bump commit that moves the ref of another marketplace entry" {
  flow_sandbox
  jq '.plugins += [{"name":"other","source":{"source":"github","repo":"o/x","ref":"stable"}}]' \
    .claude-plugin/marketplace.json >m.tmp && mv m.tmp .claude-plugin/marketplace.json
  git add -A
  git commit -q -m "feat: add another entry"
  run="$(git rev-parse HEAD)"
  git push -q origin main
  git fetch -q origin
  bump_release "${run}" 1.3.0 1
  jq '.plugins[1].source.ref = "main"' .claude-plugin/marketplace.json >m.tmp && mv m.tmp .claude-plugin/marketplace.json
  commit_tag 1.3.0
  run release_guard v1.3.0 v1.2.0
  [ "${status}" -ne 0 ]
  output_has ".claude-plugin/marketplace.json changes more than the version and the entry's ref"
}

# run_with_readme replaces the README on main with $1 and makes that commit the Run commit.
run_with_readme() {
  printf '%s' "$1" >README.md
  git add -A
  git commit -q -m "docs: change the README install section"
  run="$(git rev-parse HEAD)"
  git push -q origin main
  git fetch -q origin
}

@test "guard refuses a README that names no npx skills tag or no APM range" {
  flow_sandbox
  run_with_readme $'apm install o/r#^1.0.0\nplain text\n'
  cut "${run}" 1.3.0 1
  refuses "README.md names no npx skills tag, expected #v1.3.0" release_guard v1.3.0 v1.2.0

  git checkout -q main
  run_with_readme $'npx skills add o/r#v1.2.0\nplain text\n'
  cut "${run}" 1.4.0 1
  refuses "README.md names no APM range, expected #^1.0.0" release_guard v1.4.0 v1.2.0
}

# notes_for prints the Release notes of v$1 against the previous release $2.
notes_for() {
  bash "${root}/.github/scripts/release.sh" notes "$@"
}

# back_merge adds to main what a squash-merged Back-merge PR for v$1 adds: a commit with a subject of the owner's choosing
# that changes only the version fields.
back_merge() {
  jq --arg v "$1" '.version = $v' .claude-plugin/plugin.json >p.tmp && mv p.tmp .claude-plugin/plugin.json
  jq --arg v "$1" '.version = $v | .plugins[0].source.ref = "v\($v)"' .claude-plugin/marketplace.json >m.tmp &&
    mv m.tmp .claude-plugin/marketplace.json
  git add -A
  git commit -q -m "feat: bring release $1 back to main (#9)"
}

# notes_sandbox adds the commits of a Release range to flow_sandbox on top of $run, and leaves the Release to the test.
notes_sandbox() {
  flow_sandbox
  git checkout -q main
  git reset -q --hard "${run}"
  commit_on_main "feat: plain feature" n1
  git commit -q --allow-empty -m "$(printf 'feat(api)!: drop the old flag\n\nBREAKING CHANGE: the old flag is gone\nand needs migration')"
  git commit -q --allow-empty -m "$(printf 'fix: tidy up\n\nBREAKING-CHANGE: hyphen footer text')"
  git commit -q --allow-empty -m "feat!: subject only"
  back_merge 1.2.1
}

@test "notes open with the breaking changes, and cover only the Release range without Bump commits" {
  notes_sandbox
  # A fix that changes only a README install tag looks like a Bump commit, but is one of the owner's changes.
  sed -i.bak 's/#v1.2.0/#v1.2.1/' README.md
  git commit -q -am "fix(readme): correct the npx skills install tag"
  # A Back-merge PR merged with a merge commit brings a Bump commit of its own.
  cut "$(git rev-parse HEAD)" 1.2.2 1
  git checkout -q main
  git merge -q --no-ff -m "chore: bring v1.2.2 back to main" release-1.2.2
  cut "$(git rev-parse HEAD)" 1.3.0 1
  run --separate-stderr notes_for v1.3.0 v1.2.0
  [ "${status}" -eq 0 ]
  expected="$(printf '%s\n' \
    '### Breaking changes' \
    '' \
    '- the old flag is gone' \
    'and needs migration' \
    '- hyphen footer text' \
    '- feat!: subject only')"
  [ "$(printf '%s\n' "${output}" | head -n 6)" = "${expected}" ]
  output_has "Plain feature"
  output_has "First run"
  output_lacks "Before the previous release"
  output_lacks "After the run"
  output_has "Correct the npx skills install tag"
  output_lacks "Bring release 1.2.1 back to main"
  output_lacks "Bring v1.2.2 back to main"
  output_lacks "Release v1.2.2"
}

# make_release runs the repository's `make release` for the Run commit $1 in the sandbox clone.
make_release() {
  make -f "${root}/Makefile" release CLAUDE=true RUN="$1"
}

origin_has_tag() {
  git -C "${origin}" rev-parse -q --verify "refs/tags/$1" >/dev/null
}

assert_origin_lacks_release() {
  ! origin_has_tag v1.3.0 &&
    [ -z "$(git -C "${origin}" for-each-ref refs/heads/release)" ] &&
    [ -z "$(git tag -l v1.3.0)" ] &&
    [ -z "$(git branch --list 'release/*')" ]
}

@test "make release pushes a tagged Bump commit above the named Run commit, and leaves main and the checkout alone" {
  flow_sandbox
  main_before="$(git -C "${origin}" rev-parse main)"
  [ "${main_before}" != "${run}" ]
  # A newer tag that was never published is not the previous release.
  git tag -a v1.9.0 -m v1.9.0 "${run}"
  git push -q origin v1.9.0
  git checkout -q -b elsewhere
  echo dirty >>README.md

  run make_release "${run}"

  [ "${status}" -eq 0 ]
  [ "$(git -C "${origin}" rev-list --parents -n 1 v1.3.0)" = "$(git -C "${origin}" rev-parse refs/heads/release/v1.3.0) ${run}" ]
  [ "$(git -C "${origin}" rev-parse main)" = "${main_before}" ]
  [ "$(git rev-parse main)" = "${main_before}" ]

  [ "$(git diff --name-only "${run}" v1.3.0 | sort | tr '\n' ' ')" = ".claude-plugin/marketplace.json .claude-plugin/plugin.json README.md " ]
  [ "$(git show v1.3.0:.claude-plugin/plugin.json | jq -r .version)" = "1.3.0" ]
  [ "$(git show v1.3.0:.claude-plugin/marketplace.json | jq -r '.version, .plugins[0].source.ref')" = "$(printf '1.3.0\nv1.3.0')" ]
  [ "$(git show v1.3.0:README.md)" = "$(printf 'npx skills add o/r#v1.3.0\napm install o/r#^1.0.0\nplain text')" ]
  run release_guard v1.3.0 v1.2.0
  [ "${status}" -eq 0 ]

  [ "$(git branch --show-current)" = "elsewhere" ]
  [ "$(tail -n 1 README.md)" = "dirty" ]
  [ "$(git worktree list | wc -l)" -eq 1 ]
}

@test "make release moves the APM range on a major release, and guard refuses one that does not" {
  flow_sandbox
  git checkout -q main
  git commit -q --allow-empty -m "feat!: break the interface"
  breaking="$(git rev-parse HEAD)"
  git push -q origin main
  run make_release "${breaking}"
  [ "${status}" -eq 0 ]
  [ "$(git show v2.0.0:README.md | grep -c '#^2.0.0')" -eq 1 ]
  run release_guard v2.0.0 v1.2.0
  [ "${status}" -eq 0 ]

  git checkout -q --detach v2.0.0
  sed -i.bak 's/#^2.0.0/#^1.0.0/' README.md
  git commit -q -a --amend -C HEAD
  git tag -f -a v2.0.0 -m v2.0.0 >/dev/null
  refuses "README.md names #^1.0.0, expected #^2.0.0" release_guard v2.0.0 v1.2.0
}

# release_stops <reason> <run-commit>: fails unless make release fails with the reason and leaves no tag or branch anywhere.
release_stops() {
  run make_release "$2"
  [ "${status}" -ne 0 ] || {
    echo "make release passes, expected: $1"
    return 1
  }
  output_has "$1" && assert_origin_lacks_release
}

@test "make release pushes nothing when it cannot read GitHub, or the Run commit is not one to release" {
  flow_sandbox
  rm "${releases}"
  release_stops "cannot be read" "${run}"
  github_has_published v1.2.0

  git checkout -q -b side "${run}"
  commit_on_main "feat: only on a side branch" side
  release_stops "not reachable from origin/main" "$(git rev-parse HEAD)"

  git checkout -q main
  printf 'no tokens here\n' >README.md
  git commit -q -am "feat: drop the install tokens"
  git push -q origin main
  release_stops "README.md names no npx skills tag" "$(git rev-parse HEAD)"

  git reset -q --hard v1.2.0
  commit_on_main "chore: tidy" tidy
  git push -q -f origin main
  release_stops "No release bump" "$(git rev-parse HEAD)"
}

@test "make release needs a Run commit" {
  flow_sandbox
  run make -f "${root}/Makefile" release CLAUDE=true
  [ "${status}" -ne 0 ]
  output_has "make release RUN="
}

# bump_for prints the next version for the Run commit $1 against the previous release $2.
bump_for() {
  bash "${root}/.github/scripts/release.sh" bump "$@"
}

@test "bump infers the next version from the previous release, whatever a newer tag or a Back-merge PR adds" {
  flow_sandbox
  run --separate-stderr bump_for "${run}" v1.2.0
  [ "${status}" -eq 0 ]
  [ "${output}" = "1.3.0" ]

  cut "${run}" 1.9.0 1
  run --separate-stderr bump_for "${run}" v1.2.0
  [ "${status}" -eq 0 ]
  [ "${output}" = "1.3.0" ]

  git checkout -q main
  back_merge 1.2.1
  run --separate-stderr bump_for "$(git rev-parse HEAD)" v1.2.0
  [ "${status}" -eq 0 ]
  [ "${output}" = "1.3.0" ]
}

@test "bump refuses a range with nothing that bumps the version" {
  flow_sandbox
  run bump_for v1.2.0 v1.2.0
  [ "${status}" -ne 0 ]
  output_has "No release bump"
}

make_next_version() {
  (
    cd "${repo}" &&
      jq . .claude-plugin/plugin.json >plugin.json.tmp && mv plugin.json.tmp .claude-plugin/plugin.json &&
      jq . .claude-plugin/marketplace.json >marketplace.json.tmp && mv marketplace.json.tmp .claude-plugin/marketplace.json &&
      make -f "${root}/Makefile" next-version
  )
}

@test "next-version does not count a Back-merge PR as a release bump" {
  flow_sandbox
  git reset -q --hard v1.2.0
  back_merge 1.2.1
  run make_next_version
  [ "${status}" -ne 0 ]
  output_has "No release bump"
}

@test "next-version counts from the published Release when a newer tag was never published" {
  flow_sandbox
  git tag -a v1.9.0 -m v1.9.0 "${run}"
  git push -q origin v1.9.0
  run --separate-stderr make_next_version
  [ "${status}" -eq 0 ]
  [ "$(printf '%s\n' "${output}" | tail -n 1)" = "1.3.0" ]
}

@test "next-version stops with a reason when GitHub cannot be read" {
  flow_sandbox
  rm "${releases}"
  run make_next_version
  [ "${status}" -ne 0 ]
  output_has "cannot be read"
}

# previous_release prints the Previous release, leaving out the tag $1 when one is given.
previous_release() {
  bash "${root}/.github/scripts/release.sh" previous "$@"
}

@test "previous prints the published Release when a newer tag was never published" {
  flow_sandbox
  git tag -a v1.9.0 -m v1.9.0 "${run}"
  git push -q origin v1.9.0
  run --separate-stderr previous_release
  [ "${status}" -eq 0 ]
  [ "${output}" = "v1.2.0" ]
}

@test "previous prints the highest version, not the first listed or the last in text order" {
  github_has_published v1.9.0 v1.10.0 v1.2.0
  run --separate-stderr previous_release
  [ "${status}" -eq 0 ]
  [ "${output}" = "v1.10.0" ]
}

@test "previous leaves out drafts, prereleases, and the tag being released" {
  cat >"${releases}" <<'JSON'
[
  {"tagName": "v1.6.0", "isDraft": true, "isPrerelease": false},
  {"tagName": "v1.5.0", "isDraft": false, "isPrerelease": true},
  {"tagName": "v1.4.0", "isDraft": false, "isPrerelease": false},
  {"tagName": "v1.3.0", "isDraft": false, "isPrerelease": false}
]
JSON
  run --separate-stderr previous_release v1.4.0
  [ "${status}" -eq 0 ]
  [ "${output}" = "v1.3.0" ]
}

@test "previous stops with a reason when no Release is published" {
  github_has_published
  run --separate-stderr previous_release
  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  output="${stderr}"
  output_has "No published v<major>.<minor>.<patch> GitHub Release found"
}

@test "previous stops with a reason of its own when GitHub cannot be read" {
  run --separate-stderr previous_release
  [ "${status}" -eq 1 ]
  [ -z "${output}" ]
  output="${stderr}"
  output_has "GitHub Releases cannot be read"
  output_lacks "No published"
}
