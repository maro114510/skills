#!/usr/bin/env bash
# A stand-in for gh that answers only `gh release list`, from the file STUB_RELEASES names, through the caller's own --jq filter.
# It fails as an unreadable GitHub does while that file is absent.
[[ "$1 $2" = "release list" ]] || {
  echo "stub gh: unexpected call: $*" >&2
  exit 64
}
[[ -f "${STUB_RELEASES}" ]] || {
  echo "stub gh: HTTP 502" >&2
  exit 1
}
filter=.
while [[ $# -gt 0 ]]; do
  [[ "$1" != --jq ]] || filter="$2"
  shift
done
exec jq -r "${filter}" "${STUB_RELEASES}"
