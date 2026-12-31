#!/usr/bin/env bash
# Breaks one place of a script at a time and reports whether its suites notice, so test changes can be compared by what they catch.
# Usage: tests/measure-faults.sh [<list>], by default tests/faults.tsv.
#
# - A row of the list holds, separated by tabs: the script, its suites separated by commas, the line number, the text on
#   that line to replace, first match only, and its replacement.
# - Prints one line per fault, `caught` or `missed`, then the number caught. A suite that runs over
#   15 minutes counts as caught, because a hang is noticed too.
# - Every suite first runs without a fault, because one that already fails would count every fault as caught.
# - Works on copies of the tracked files under a temporary directory. A broken script can do anything, so it runs in the
#   macOS sandbox: no network, no write outside its own copy and the temporary files below, no signal to a process outside, and no agent CLI on PATH.
#   mktemp writes to the user's temporary directory and Bash 3.2 writes here-documents to /tmp, whatever TMPDIR says.
#   Only ps runs outside it, because macOS refuses a setuid program inside, and it changes nothing.
#
# | Exit | Meaning |
# |---|---|
# | 0 | Every fault was tried |
# | 1 | A suite fails without a fault |
# | 2 | The list does not match the scripts, or the sandbox is missing |
set -euo pipefail

if ! command -v sandbox-exec >/dev/null; then
  echo "error: sandbox-exec is needed, because a broken script can write or signal anywhere" >&2
  exit 2
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
list="${1:-${root}/tests/faults.tsv}"
work="$(cd "$(mktemp -d /tmp/faults.XXXXXX)" && pwd -P)"
pool=""
trap 'chmod -R u+rwX "${work}"; rm -rf "${work}"' EXIT
trap 'cancel 130' INT
trap 'cancel 143' TERM HUP

# pooled <command>...: runs the workers in a process group of their own, so a cancelled run can stop all of them.
pooled() {
  set -m
  "$@" <&0 &
  pool=$!
  set +m
  wait "${pool}"
  pool=""
}

# cancel <exit>: stops the workers, which kill their suites, and waits for them, because the copies are removed on exit.
cancel() {
  trap '' INT TERM HUP
  if [[ -n "${pool}" ]]; then
    kill -TERM -- "-${pool}" 2>/dev/null || true
    while kill -0 -- "-${pool}" 2>/dev/null; do sleep 0.1; done
  fi
  exit "$1"
}

awk -F '\t' -v root="${root}/" '
  { file = root $1; at = 0
    while ((getline text < file) > 0) if (++at == $3) break
    close(file)
    if (at != $3 || !index(text, $4)) { printf "error: %s:%s does not hold: %s\n", $1, $3, $4; bad = 1 } }
  END { exit bad }' "${list}" >&2 || exit 2

# Only the tools the suites use are on PATH, so no agent CLI beside them can be started.
mkdir "${work}/bin"
for tool in bash bats gh git git-cliff jq node perl python3 timeout; do
  path="$(command -v "${tool}")" || continue
  # A version manager's shim reads its settings from the home directory, which the run replaces.
  [[ "${path}" != */shims/* ]] || path="$(mise which "${tool}")"
  ln -s "${path}" "${work}/bin/${tool}"
done

mkdir "${work}/base"
git -C "${root}" ls-files -z | (cd "${root}" && tar --null -T - -cf -) | tar -xf - -C "${work}/base"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
git -C "${work}/base" init -q
git -C "${work}/base" add -A
git -C "${work}/base" -c user.name=t -c user.email=t@example.invalid commit -qm base

export FAULT_WORK="${work}"
# Outside macOS, where the tests replace the sandbox, getconf does not know the name and nothing reads the value.
FAULT_USER_TEMP="$(cd "$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null || echo /tmp)" && pwd -P)"
export FAULT_USER_TEMP

# passes <copy> <suite>...: true when every suite passes on the copy.
passes() {
  local copy="$1" suite
  shift
  mkdir -p "${copy}.home"
  for suite in "$@"; do
    # shellcheck disable=SC2016 # The variables are Perl's.
    # The suite gets a process group of its own, so the limit also stops what it started.
    (cd "${copy}" && env -i HOME="${copy}.home" TMPDIR="${copy}.home" LANG=en_US.UTF-8 TERM=dumb PATH="${FAULT_PATH}" \
      perl -e 'my $limit = shift; my $pid = fork // die; if (!$pid) { setpgrp(0, 0); exec @ARGV or die }
        $SIG{ALRM} = $SIG{TERM} = $SIG{INT} = $SIG{HUP} = sub { kill "KILL", -$pid; exit 124 }; alarm $limit; waitpid $pid, 0; exit($? ? 1 : 0)' 900 \
      sandbox-exec -D COPY="${copy}" -D TEMP="${copy}.home" -D USER_TEMP="${FAULT_USER_TEMP}" -p '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))(deny file-write*)(allow file-write* (subpath (param "COPY")) (subpath (param "TEMP")) (subpath (param "USER_TEMP")) (regex #"^/private/tmp/sh-thd") (subpath "/dev"))(deny signal)(allow signal (target same-sandbox))(allow process-exec (literal "/bin/ps") (with no-sandbox))' \
      bats "${suite}") </dev/null >"${copy}.log" 2>&1 || return 1
  done
}

clean() {
  local copy="${FAULT_WORK}/clean.$$"
  cp -R "${FAULT_WORK}/base" "${copy}"
  passes "${copy}" "$1" || echo "error: $1 fails without a fault" >>"${FAULT_WORK}/broken"
}

# try <number> <row>: writes the verdict of one row to a file of its own, so the report keeps the order of the list.
try() {
  local copy="${FAULT_WORK}/$1" script suites line old new verdict=missed
  IFS=$'\t' read -r script suites line old new <<<"$2"
  cp -R "${FAULT_WORK}/base" "${copy}"
  FAULT_OLD="${old}" FAULT_NEW="${new}" awk -v at="${line}" '
    NR == at { i = index($0, ENVIRON["FAULT_OLD"])
      $0 = substr($0, 1, i - 1) ENVIRON["FAULT_NEW"] substr($0, i + length(ENVIRON["FAULT_OLD"])) }
    { print }' "${FAULT_WORK}/base/${script}" >"${copy}/${script}"
  IFS=, read -r -a suites <<<"${suites}"
  passes "${copy}" "${suites[@]}" || verdict=caught
  printf '%s\t%s\t%s\t%s\t%s\n' "${verdict}" "${script}" "${line}" "${old}" "${new}" >"${copy}.verdict"
  chmod -R u+rwX "${copy}" "${copy}.home"
  rm -rf "${copy}" "${copy}.home"
}
export -f passes clean try
export FAULT_PATH="${work}/bin:/usr/bin:/bin:/usr/sbin:/sbin"
[[ "$(command -v sandbox-exec)" = /usr/bin/* ]] || FAULT_PATH="$(dirname "$(command -v sandbox-exec)"):${FAULT_PATH}"

# shellcheck disable=SC2016 # $1 expands in the bash -c child, not here.
pooled xargs -0 -n 1 -P 4 bash -c 'clean "$1"' _ < <(cut -f2 "${list}" | tr ',' '\n' | sort -u | tr '\n' '\0')
if [[ -s "${work}/broken" ]]; then
  sort "${work}/broken" >&2
  exit 1
fi

# shellcheck disable=SC2016 # $1 and $2 expand in the bash -c child, not here.
pooled xargs -0 -n 2 -P 4 bash -c 'try "$1" "$2"' _ < <(awk '{ printf "%04d%c%s%c", NR, 0, $0, 0 }' "${list}")
cat "${work}"/*.verdict
echo "$(cat "${work}"/*.verdict | grep -c '^caught') of $(wc -l <"${list}" | tr -d ' ') caught"
