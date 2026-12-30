# shellcheck shell=bash
# Helpers that keep the version log's external commands away from the real host.

# Links into directory $1 testdata/fake-apm.sh as apm, and testdata/fake-agent.sh, which reports a fixed version, as each
# harness command $1 does not hold yet. A test that puts a file of its own at one of these paths removes the link first,
# because a write goes through it into the repository.
fake_version_commands() {
  local name
  ln -s "${BATS_TEST_DIRNAME}/testdata/fake-apm.sh" "$1/apm"
  for name in claude opencode dsh; do
    [ -e "$1/${name}" ] || ln -s "${BATS_TEST_DIRNAME}/testdata/fake-agent.sh" "$1/${name}"
  done
}
