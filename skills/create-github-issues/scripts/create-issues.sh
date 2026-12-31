#!/usr/bin/env bash
# Creates the approved Issues of one create-github-issues run, with their relations, and reads the relations back from GitHub.
# Usage: create-issues.sh <owner>/<repo> <plan file>
#
# - The plan is {"issues": [{"id", "title", "body_file", "blocked_by"}]}, in any order.
# - An id is Epic, Tn, Tn.m, Pn, or Vn, and names the parent: a Tn has the Epic, if any, a Tn.m has its Tn, and any other has none.
# - blocked_by holds ids of the plan, and may be left out when empty.
# - create-issues.jq holds every rule: the checks, the order, what a failed create leaves out, the token replacement, and the comparison.
# - Every check of the plan and the bodies runs before the first write.
# - Progress is kept in <plan file>.state, so the same command resumes an interrupted run and never creates an Issue twice.
#   Once that file exists, the plan and the body files are not read again.
#
# Output, one line each, with tabs between the fields:
#
# | Line | Meaning |
# |---|---|
# | created, id, #number, title, URL | The Issue exists |
# | failed, id, title, reason | It was not created: the error of gh, or the Issue it needs that was not created |
# | dropped, id, #number, blocker id | The Issue exists without this blocked-by relation, because the blocker was not created |
# | unsaved, id, #number, error | The tokens in its body were not replaced |
# | mismatch, id, #number, difference | A relation on GitHub is not the planned one, or could not be read |
#
# Exit: 0 all created as planned, 1 a line other than created was printed, or the run stopped with an error, 2 bad usage or a failed check, with nothing written.
# shellcheck disable=SC2016 # The variables in single quotes belong to jq and GraphQL.
set -uo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

die() {
  echo "create-issues: $2" >&2
  exit "$1"
}

[[ $# -eq 2 && "$1" =~ ^[^/]+/[^/]+$ ]] || die 2 "Usage: create-issues.sh <owner>/<repo> <plan file>"
repo="$1"
plan="$2"
state="${plan}.state"
id=""
err="$(mktemp)" || die 2 "cannot create a temporary file"
trap 'rm -f "${err}" "${state}.new"' EXIT

# rule <filter> [<jq option>...]: runs a filter that can use create-issues.jq on the state, with the current Issue in $id.
rule() {
  local filter="$1"
  shift
  jq -r -L "${dir}" --arg id "${id}" "$@" "include \"create-issues\"; ${filter}" "${state}"
}

# save <filter> [<jq option>...]: replaces the state with the filter's result.
save() {
  { rule "$@" >"${state}.new" && mv "${state}.new" "${state}"; } || die 1 "cannot save ${state}"
}

error_line() { tr '\n\t' '  ' <"${err}" | sed 's/ *$//'; }

# Prints the URL of the one Issue whose title is that of $id, and nothing when none or several have it.
find_by_title() {
  local title found
  title="$(rule 'entry($id).title')" || return
  found="$(gh issue list --repo "${repo}" --state all --search "in:title ${title}" --json title,url)" || return
  jq -r --arg title "${title}" 'map(select(.title == $title)) | if length == 1 then .[0].url else empty end' <<<"${found}"
}

create() {
  local step title parent blockers args url error=""
  step="$(rule 'step($id)')" || die 1 "cannot read ${state}"
  { IFS= read -r title; read -r parent; read -r blockers; } <<<"${step}"
  args=(--repo "${repo}" --title "${title}")
  [[ -z "${parent}" ]] || args+=(--parent "${parent}")
  [[ -z "${blockers}" ]] || args+=(--blocked-by "${blockers}")
  save 'entry($id).started = true'
  if ! url="$(rule 'entry($id).body' -j | gh issue create "${args[@]}" --body-file - 2>"${err}")"; then
    url=""
    error="$(error_line)"
    # The Issue may exist after a server error, and creating it again would leave a duplicate.
    if [[ "${error}" == *"HTTP 5"* ]]; then
      url="$(find_by_title 2>"${err}")" || error+=" (and the search for its title failed: $(error_line))"
    fi
  fi
  save 'entry($id) += if $url == "" then {error: $error} else {url: $url} end' --arg url "${url}" --arg error "${error}"
}

if [[ ! -e "${state}" ]]; then
  paths="$(jq -r '.issues[].body_file' "${plan}")" || die 2 "cannot read the plan ${plan}"
  bodies=()
  while IFS= read -r path; do
    bodies+=(--rawfile "body$((${#bodies[@]} / 3))" "${path}")
  done <<<"${paths}"
  jq -L "${dir}" "${bodies[@]}" 'include "create-issues";
    .issues |= [to_entries[] | .value + {body: $ARGS.named["body\(.key)"]}] | prepared' "${plan}" >"${state}.new" ||
    die 2 "cannot read the plan ${plan} or one of its body files"
  problems="$(state="${state}.new" rule problems)" || die 2 "cannot check the plan ${plan}"
  [[ -z "${problems}" ]] || die 2 "nothing was created:"$'\n'"${problems}"
  mv "${state}.new" "${state}" || die 2 "cannot save ${state}"
fi

ids="$(rule '.issues[].id')" || die 1 "cannot read ${state}"
for id in ${ids}; do
  now="$(rule 'progress($id)')" || die 1 "cannot read ${state}"
  case "${now}" in
  settled) ;;
  ready) create ;;
  started)
    # An earlier run ended during this create.
    url="$(find_by_title)" || die 1 "cannot search for the title of ${id}"
    [[ -n "${url}" ]] || die 1 "cannot tell whether ${id} was created, because not exactly one Issue has its title"
    save 'entry($id).url = $url' --arg url "${url}"
    ;;
  # The rest of the line names the Issue that this one needs.
  *) save 'entry($id).error = $now' --arg now "${now}" ;;
  esac
done

lines="$(rule report)" || die 1 "cannot read ${state}"

# Containers before the Epic.
ids="$(rule '.issues | reverse[] | select(.url and .children != []).id')" || die 1 "cannot read ${state}"
for id in ${ids}; do
  number="$(rule 'entry($id) | number')" || die 1 "cannot read ${state}"
  rule 'replaced($id)' -j | gh issue edit "${number}" --repo "${repo}" --body-file - >/dev/null 2>"${err}" ||
    lines+=$'\n'"unsaved"$'\t'"${id}"$'\t'"#${number}"$'\t'"$(error_line)"
done

# What gh printed is not proof of a relation, so each is read back.
# Issue has no field blockedByIssues. When a field is unknown, this lists them: gh api graphql -f query='{ __type(name:"Issue"){ fields { name } } }'
ids="$(rule '.issues[] | select(.url and related).id')" || die 1 "cannot read ${state}"
for id in ${ids}; do
  number="$(rule 'entry($id) | number')" || die 1 "cannot read ${state}"
  if answer="$(gh api graphql -f owner="${repo%/*}" -f name="${repo#*/}" -F number="${number}" -f query='
    query($owner: String!, $name: String!, $number: Int!) {
      repository(owner: $owner, name: $name) {
        issue(number: $number) {
          id
          parent { number }
          blockedBy(first: 100) { nodes { number } }
          subIssues(first: 100) { nodes { id number } }
        }
      }
    }' 2>"${err}")"; then
    found="$(rule 'mismatches($id; $answer.data.repository.issue)' --argjson answer "${answer}")" || die 1 "unexpected answer for #${number}"
  else
    found="could not be read: $(error_line)"
  fi
  while IFS= read -r difference; do
    [[ -z "${difference}" ]] || lines+=$'\n'"mismatch"$'\t'"${id}"$'\t'"#${number}"$'\t'"${difference}"
  done <<<"${found}"
done

echo "${lines}"
! grep -qv '^created'$'\t' <<<"${lines}"
