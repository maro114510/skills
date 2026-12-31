#!/usr/bin/env bash
# A stand-in for oe-ready.sh that gives oe wait the runs a test wrote.
#
# - OE_RUNS names a file with one line for each run: the exit code, a space, and the lines of the output joined by "/", where a tab is written as ":".
# - A run past the last line repeats it.
# - Each run adds a line to $OE_RUNS.count.
set -euo pipefail

echo >>"${OE_RUNS}.count"
runs=()
while IFS= read -r run; do runs+=("${run}"); done <"${OE_RUNS}"
counted=()
while IFS= read -r line; do counted+=("${line}"); done <"${OE_RUNS}.count"
n="${#counted[@]}"
last="${#runs[@]}"
read -r code lines <<<"${runs[(n < last ? n : last) - 1]}"
lines="${lines//:/$'\t'}"
[[ -z "${lines}" ]] || printf '%s\n' "${lines//\//$'\n'}"
((code == 0)) || echo "oe ready: run ${n} failed" >&2
exit "${code}"
