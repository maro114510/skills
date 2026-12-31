#!/usr/bin/env bash
# Runs every bats suite under skills/ and tests/, one bats process per file, and exits 1 naming each failing file.
# Usage: tests/run-bats.sh [<shard>/<total>], with BATS_JOBS files at a time, by default the CPU count.
# A run starts the largest files first, so the last workers hold short ones.
# Files run through xargs -P, not bats --jobs, because bats --jobs needs GNU parallel.
# Shard k/n runs the cases whose ordinal across every suite, files sorted, leaves k-1 modulo n, so all shards together
# run every case once and each shard runs its share of every file's cases. A test keeps its state in its own bats temp
# directory, so the cases of one file split across shards stay independent.
# A test-*.sh file is a second test format that no run would discover, so it fails the run before any suite starts.
# tests/bats-version holds the one bats version CI installs; a local bats that differs prints a warning and the run goes on.
set -euo pipefail

shard="${1:-}"
mine=""
total=""
if (($# > 1)); then
  echo "error: usage: tests/run-bats.sh [<shard>/<total>]" >&2
  exit 2
fi
if [[ -n "${shard}" ]]; then
  [[ "${shard}" =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]] || {
    echo "error: shard must be <shard>/<total> with 1 <= shard <= total: ${shard}" >&2
    exit 2
  }
  mine="${BASH_REMATCH[1]}"
  total="${BASH_REMATCH[2]}"
  if ((mine > total)); then
    echo "error: shard must be <shard>/<total> with 1 <= shard <= total: ${shard}" >&2
    exit 2
  fi
fi

cd "$(dirname "$0")/.."
stray="$(find skills tests -name 'test-*.sh' | sort)"
if [[ -n "${stray}" ]]; then
  echo "${stray}" | sed 's/^/FAIL /'
  echo "error: write each shell test as a .bats file, which this runner discovers" >&2
  exit 1
fi
pinned="$(tr -d '[:space:]' <tests/bats-version 2>/dev/null || true)"
local_version="$(bats --version | sed 's/^Bats //')"
if [[ "${local_version}" != "${pinned}" ]]; then
  echo "warning: local bats is ${local_version}, but CI runs ${pinned} from tests/bats-version" >&2
fi
jobs="${BATS_JOBS:-$(getconf _NPROCESSORS_ONLN)}"
logs="$(mktemp -d)"
trap 'rm -rf "${logs}"' EXIT
export BATS_RUN_LOGS="${logs}"

# run_one <file>: runs one suite into its own log, so parallel output never interleaves.
# A shard writes the filter its share of <file> holds under ${BATS_RUN_LOGS}/filters, named as the log is.
# shellcheck disable=SC2329 # xargs calls it through bash -c.
run_one() {
  local log filter_file filter=""
  log="${BATS_RUN_LOGS}/$(printf '%s' "$1" | tr / _).log"
  filter_file="${BATS_RUN_LOGS}/filters/$(printf '%s' "$1" | tr / _)"
  [[ ! -f "${filter_file}" ]] || filter="$(cat "${filter_file}")"
  if [[ -n "${filter}" ]]; then
    if bats --filter "${filter}" "$1" >"${log}" 2>&1; then
      echo "ok $1"
    else
      printf '%s\0' "$1" >>"${BATS_RUN_LOGS}/failed"
    fi
  else
    if bats "$1" >"${log}" 2>&1; then
      echo "ok $1"
    else
      printf '%s\0' "$1" >>"${BATS_RUN_LOGS}/failed"
    fi
  fi
}
export -f run_one

if [[ -z "${shard}" ]]; then
  # The largest file starts first, so the last workers hold short ones. Files of one size go by name.
  # shellcheck disable=SC2016 # The variables expand in Perl and in the bash -c child, not here.
  find skills tests -name '*.bats' -print0 |
    perl -0 -e 'chomp(my @files = <>); print map { "$_\0" } sort { -s $b <=> -s $a || $a cmp $b } @files' |
    xargs -0 -n 1 -P "${jobs}" bash -c 'run_one "$1"' _
else
  mkdir -p "${logs}/filters"
  : >"${logs}/files"
  # Each suite's cases take ordinals in file order, the way a serial run reads them, and shard k takes every nth.
  # A case title is an extended regular expression to bats --filter, so every metacharacter is escaped and anchored.
  # Sharding supports double-quoted @test titles and rejects other declaration forms before running a suite.
  # shellcheck disable=SC2016 # $0 and $1 inside the awk program expand in awk, not here.
  find skills tests -name '*.bats' -print0 | sort -z | xargs -0 awk -v shard="${mine}" -v total="${total}" \
    -v list="${logs}/files" -v filters="${logs}/filters" '
    function esc(s,   out, i, c) {
      out = ""
      for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (index("\\.^$*+?()[]{}|", c) > 0) c = "\\" c
        out = out c
      }
      return out
    }
    FNR == 1 { order[++nf] = FILENAME }
    { gsub(/\r/, "") }
    /^[[:blank:]]*@test([[:blank:]]|$)/ || /\{[[:blank:]]+#[[:blank:]]*@test[[:blank:]]*$/ {
      # Bats takes the title up to the last opening brace preceded by whitespace.
      match($0, /^[[:blank:]]*@test[[:blank:]]+.*[^[:blank:]][[:blank:]]+\{/)
      declaration = substr($0, 1, RLENGTH)
      if (declaration !~ /^[[:blank:]]*@test[[:blank:]]+".+"[[:blank:]]+\{$/) {
        printf "error: unsupported test declaration for sharding in %s:%d: %s\n", FILENAME, FNR, $0 > "/dev/stderr"
        bad = 1
        exit 1
      }
      sub(/^[^"]*"/, "", declaration)
      sub(/"[[:blank:]]+\{$/, "", declaration)
      n++
      if ((n - 1) % total == shard - 1) {
        filter[FILENAME] = (filter[FILENAME] == "" ? "" : filter[FILENAME] "|") esc(declaration)
        held[FILENAME]++
      }
    }
    END {
      if (bad) exit 1
      # Ordinals above follow the sorted order; the run starts the largest share first so the last workers hold short batches.
      for (i = 1; i <= nf; i++) {
        if (!(order[i] in held)) continue
        m++
        file[m] = order[i]
        size[m] = held[order[i]]
      }
      for (i = 2; i <= m; i++) {
        for (j = i; j > 1 && size[j] > size[j - 1]; j--) {
          swap = file[j]
          file[j] = file[j - 1]
          file[j - 1] = swap
          swap = size[j]
          size[j] = size[j - 1]
          size[j - 1] = swap
        }
      }
      for (i = 1; i <= m; i++) {
        printf "%s%c", file[i], 0 > list
        name = file[i]
        gsub(/\//, "_", name)
        print "^(" filter[file[i]] ")$" > (filters "/" name)
      }
    }' ||
    exit 1
  # GNU xargs runs the command once even on an empty list, so a shard whose share holds no file would run bats with no file.
  if [[ -s "${logs}/files" ]]; then
    # shellcheck disable=SC2016 # $1 expands in the bash -c child, not here.
    xargs -0 -n 1 -P "${jobs}" bash -c 'run_one "$1"' _ <"${logs}/files"
  fi
fi

[[ -s "${logs}/failed" ]] || exit 0
while IFS= read -r -d '' file; do
  cat "${logs}/$(printf '%s' "${file}" | tr / _).log"
done <"${logs}/failed"
sort -z "${logs}/failed" | while IFS= read -r -d '' file; do
  printf 'FAIL %s\n' "${file}"
done
exit 1
