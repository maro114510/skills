#!/usr/bin/env bash
# A stand-in for gh that never reaches GitHub. FAKE_GH names its directory.
#
# - `gh repo view` names the repository of the clone's origin, and fails when FAKE_GH_FAILS is repo.
# - A read prints the answers saved as <read>.<page>.json: only the first page without --paginate, every page with it, as gh does.
# - A write is added to the file writes as its name and its variables, with a body file as its text.
# - The read or write named in FAKE_GH_FAILS fails: a read after its first page, a write before anything is written.
if [[ "$1 $2" == "repo view" ]]; then
  [[ "${FAKE_GH_FAILS:-}" != repo ]] || exit 1
  origin="$(git remote get-url origin)" || exit 1
  origin="${origin#https://github.com/}"
  echo "${origin%.git}"
  exit 0
fi

paginate="" query="" variables=""
while [[ $# -gt 0 ]]; do
  case "$1" in
  --paginate) paginate=1 ;;
  -f | -F)
    case "$1 $2" in
    *" query="*) query="$2" ;;
    "-F "*=@*) variables+=" ${2%%=*}=$(cat "${2#*=@}")" || exit 1 ;;
    *) variables+=" $2" ;;
    esac
    shift
    ;;
  esac
  shift
done

case "${query}${variables}" in
*"createDiscussion("*) call=createDiscussion ;;
*"addDiscussionComment("*) call=addDiscussionComment ;;
*"updateDiscussion("*) call=updateDiscussion ;;
*"closeDiscussion("*) call=closeDiscussion ;;
*"search("*" q=repo:maro114510/skills some words") call=search ;;
*"discussion(number"*" n=7") call=discussion ;;
*"node("*" c=C1 endCursor=R100") call=replies ;;
*)
  echo "unexpected gh call: ${query}${variables}" >&2
  exit 1
  ;;
esac

case "${query}" in
query=mutation*)
  [[ "${FAKE_GH_FAILS:-}" != "${call}" ]] || exit 1
  echo "${call}${variables}" >>"${FAKE_GH}/writes"
  echo "{\"data\":\"${call} answered\"}"
  ;;
*)
  cat "${FAKE_GH}/${call}.1.json"
  [[ "${FAKE_GH_FAILS:-}" != "${call}" ]] || exit 1
  [[ -z "${paginate}" || ! -e "${FAKE_GH}/${call}.2.json" ]] || cat "${FAKE_GH}/${call}.2.json"
  ;;
esac
