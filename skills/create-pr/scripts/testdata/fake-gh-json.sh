#!/usr/bin/env bash
# A stand-in for gh that answers each REST call from a JSON file in FAKE_GH named for its method and path, through the real jq,
# so the caller's own --jq expressions run. `pr view` reads GET_pr-view.json.
#
# - A file fail.<name> makes that call fail with the file's content.
# - Each call appends "token=<GH_TOKEN or none> <arguments>" to FAKE_GH/calls.
printf 'token=%s %s\n' "${GH_TOKEN:-none}" "$*" >>"${FAKE_GH}/calls"
method=GET path="" expr=. silent=0
if [[ "$1 ${2:-}" == "pr view" ]]; then
  path=pr-view
  shift 2
fi
[[ "${1:-}" != api ]] || shift
while [[ $# -gt 0 ]]; do
  case "$1" in
  -X) method="$2" && shift ;;
  --jq) expr="$2" && shift ;;
  -f | -F | --repo | --json) shift ;;
  --silent) silent=1 ;;
  *) [[ -n "${path}" ]] || path="$1" ;;
  esac
  shift
done
name="${method}_${path//\//_}"
if [[ -f "${FAKE_GH}/fail.${name}" ]]; then
  cat "${FAKE_GH}/fail.${name}" >&2
  exit 1
fi
[[ -f "${FAKE_GH}/${name}.json" ]] || {
  echo "unexpected gh: ${name}" >&2
  exit 1
}
[[ "${silent}" == 1 ]] || jq -r "${expr}" "${FAKE_GH}/${name}.json"
