#!/usr/bin/env bash

PORTABLE_AGENT_KEYS='description mode name'

# Print keys outside the portable whitelist from the top-level frontmatter.
nonportable_agent_keys() {
  awk -v allowed="${PORTABLE_AGENT_KEYS}" '
    BEGIN {
      count = split(allowed, keys, " ")
      for (i = 1; i <= count; i++) portable[keys[i]] = 1
    }
    NR == 1 {
      if ($0 !~ /^---[[:space:]]*$/) exit
      next
    }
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
      if (!(key in portable)) print key
    }
  ' "$1"
}
