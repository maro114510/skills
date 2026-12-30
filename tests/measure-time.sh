#!/usr/bin/env bash
# Prints how long the shell suites take, to compare before and after a change on the same, otherwise idle machine.
# Usage: tests/measure-time.sh
#
# Prints lines of seconds, a tab, and what took them: the full run of tests/run-bats.sh, then each suite run alone from the
# slowest down, then the sum of those. Exits 1 as soon as a run fails, because the time of a failed run compares with nothing,
# and names the file that holds the output of that run.
set -euo pipefail

cd "$(dirname "$0")/.."
log="$(mktemp)"
export log

# timed <name> <command>...: runs the command and prints its time.
timed() {
  local name="$1"
  shift
  perl -MTime::HiRes=time -e '
    my $name = shift; my $start = time;
    open(my $out, ">&", \*STDOUT); open(STDOUT, ">", "$ENV{log}");
    system(@ARGV) == 0 or do { print STDERR "error: failed: $name, see $ENV{log}\n"; exit 1 };
    printf $out "%.1f\t%s\n", time - $start, $name' "${name}" "$@"
}

timed "full run" tests/run-bats.sh </dev/null
each="$(find skills tests -name '*.bats' | sort | while IFS= read -r suite; do
  timed "${suite}" bats "${suite}" </dev/null || exit 1
done)"
sort -rn <<<"${each}"
rm -f "${log}"
awk -F '\t' '{ sum += $1 } END { printf "%.1f\tsum of the suites\n", sum }' <<<"${each}"
