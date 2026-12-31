#!/usr/bin/env bash
# A stand-in for gh that logs each call to the file CALLS names and answers the list request with STUB_LIST.
# A call whose arguments contain STUB_FAIL exits 1.
echo "$*" >>"${CALLS}"
if [[ -n "${STUB_FAIL:-}" && "$*" == *"${STUB_FAIL}"* ]]; then
  echo "gh: boom" >&2
  exit 1
fi
if [[ "$*" == *"--method"* ]]; then echo '{"id": 1}'; else echo "${STUB_LIST:-[]}"; fi
