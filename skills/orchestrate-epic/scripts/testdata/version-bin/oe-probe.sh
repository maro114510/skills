# shellcheck shell=bash
# A subcommand for the tests of oe-version.sh, which sources it as it does every other one: it answers from the functions of
# oe-version.sh for many hosts in one process, and leaves no line in the log.
#
# | Arguments | Prints |
# |---|---|
# | install <listing>... | The install record's commit, tree, and failed command, one line for each listing |
# | instructions <directory>... | The hash of the instructions Claude Code loads from each directory |
# shellcheck disable=SC2034 # oe-version.sh reads it when the subcommand exits.
version_log=""
what="$1"
shift
for given in "$@"; do
  case "${what}" in
  install) FAKE_APM_LISTING="${given}" version_read_install ;;
  instructions) CLAUDE_CONFIG_DIR="${given}" instruction_hash claude ;;
  *) exit 64 ;;
  esac
done
exit 0
