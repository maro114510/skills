#!/usr/bin/env bash
# A stand-in for gh that serves pr-state.sh page1.json, page2.json for a comments cursor, and thread.json for a thread node, from
# FAKE_GH, and adds each call's arguments as one line to calls. It fails while a file fail exists.
printf '%s\n' "$*" | tr '\n' ' ' >>"${FAKE_GH}/calls"
echo >>"${FAKE_GH}/calls"
[[ ! -e "${FAKE_GH}/fail" ]] || {
  echo "HTTP 502" >&2
  exit 1
}
for a in "$@"; do
  case "${a}" in
  cComments=*) exec cat "${FAKE_GH}/page2.json" ;;
  id=*) exec cat "${FAKE_GH}/thread.json" ;;
  *) ;;
  esac
done
cat "${FAKE_GH}/page1.json"
