#!/usr/bin/env bash
# The real git, named by REAL_GIT, except that another run's push of the Issue branch lands right before the first push.
if [[ "$1" == push && ! -e "${RACED}" ]]; then
  : >"${RACED}"
  "${REAL_GIT}" push -q origin main:refs/heads/feat/issue-7
fi
exec "${REAL_GIT}" "$@"
