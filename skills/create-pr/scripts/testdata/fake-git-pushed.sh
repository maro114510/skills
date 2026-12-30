#!/usr/bin/env bash
# The real git, named by REAL_GIT, except that ls-remote answers as if HEAD were pushed.
if [[ "$1" == ls-remote ]]; then
  printf '%s\t%s\n' "$("${REAL_GIT}" rev-parse HEAD)" "$3"
  exit 0
fi
exec "${REAL_GIT}" "$@"
