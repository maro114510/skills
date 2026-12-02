#!/usr/bin/env bash
# What tests/validate-agent-portability.sh and tests/validate-apm.sh share about agents/*.md: the portable
# frontmatter keys, the reader of a file's keys, and the list of agents. Source this file; it runs nothing.

# shellcheck disable=SC2034 # The sourcing scripts read it.
PORTABLE_AGENT_KEYS='name description mode'

# agent_names <agents-dir>: the name of each <agents-dir>/*.md, one per line, without the extension.
agent_names() {
  local path
  for path in "$1"/*.md; do
    [[ -f "${path}" ]] || continue
    path="${path##*/}"
    printf '%s\n' "${path%.md}"
  done
}

# frontmatter_keys <file>: the top-level keys between the file's opening and closing --- fences, one per line.
# A file whose first line is not a fence has no frontmatter and yields nothing.
frontmatter_keys() {
  awk '
    BEGIN { infront = 0 }
    NR == 1 {
      if ($0 ~ /^---[[:space:]]*$/) infront = 1
      next
    }
    !infront { exit }
    /^---[[:space:]]*$/ { exit }
    /^[[:space:]]*$/ { next }
    /^[[:space:]]*#/ { next }
    /^[[:space:]]/ { next }
    {
      if (match($0, /^[^:]+:/)) {
        key = substr($0, 1, RLENGTH - 1)
        sub(/[[:space:]]+$/, "", key)
      } else {
        key = $0
      }
      print key
    }
  ' "$1"
}
