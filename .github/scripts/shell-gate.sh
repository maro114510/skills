#!/usr/bin/env bash
# Whether a change needs the jobs of .github/workflows/lint-shell.yml, and whether their results allow a merge.
# Usage: shell-gate.sh decide <base> <head>
#          Prints needed=true or needed=false for the change between the two commits of the current repository.
# Exit: 0 decided, 1 the diff cannot be read, 2 bad usage.
set -uo pipefail

usage() {
  echo "usage: shell-gate.sh decide <base> <head>" >&2
  exit 2
}

# documentation <path>: whether no shell check reads the file. Every path not named here runs the checks.
# Only Markdown, because ShellCheck reads a script wherever it lies, also under docs/.
documentation() {
  case "$1" in
  docs/*.md) return 0 ;;
  */*) return 1 ;;
  *.md) return 0 ;;
  *) return 1 ;;
  esac
}

decide() {
  local list path files=0 others=0 needed=true
  list="$(mktemp)" || exit 1
  # shellcheck disable=SC2064 # The path is known now, and the local is gone when the trap runs.
  trap "rm -f '${list}'" EXIT
  # --no-renames lists the old path of a moved file too. A file, not a pipe, so a diff that fails midway is never judged.
  git diff --name-only --no-renames -z "$1" "$2" -- >"${list}" || {
    echo "error: the diff cannot be read, so whether the checks are needed is unknown" >&2
    exit 1
  }
  while IFS= read -r -d '' path; do
    files=$((files + 1))
    documentation "${path}" || others=$((others + 1))
  done <"${list}"
  ((files > 0 && others == 0)) && needed=false
  # Counts only: a file name comes from the pull request, and the runner reads commands from the log.
  echo "${files} changed files, ${others} of them not documentation" >&2
  echo "needed=${needed}"
}

case "${1:-}" in
decide)
  [[ $# -eq 3 && -n "$2" && -n "$3" ]] || usage
  decide "$2" "$3"
  ;;
*) usage ;;
esac
