#!/bin/bash
# A stand-in for gh in the tests of create-linked-pr.sh, whose state files are in STUB_DIR:
# - default, base, body: repo default branch, PR base and PR body
# - missing: issue numbers that do not exist
# - open.<n>: open sub-issue count of issue <n>, 0 when absent
# - subs_fail: reading the issue fails for a reason other than its absence
# - created_body, edited_body: body sent when creating or editing the PR
# - meta: the call that set the PR's assignees
# - create_fail, pr_view_fail, link_noop, web_fail, meta_fail, user_fail: force that failure
# - refs: linked issue numbers. lag: reads that still return the old list
# - gql_exhausted: every GraphQL call fails on the rate limit
# - mergeable: the PR's mergeable answers, one line per read with the last one repeating, true when absent; an empty line is null
# - app: gh acts as a GitHub App installation, which cannot read its user but can list its installation's repositories
# The script must use REST wherever REST can do the job, so a GraphQL-only subcommand that has a REST equivalent always fails here.
d="${STUB_DIR}"
printf '%s\n' "$*" >>"${d}/log"
args=" $* "
# read_or <file> <default>: prints the state file, or the default when it is absent, without starting a process.
read_or() {
  if [[ -f "${d}/$1" ]]; then printf '%s\n' "$(<"${d}/$1")"; else printf '%s\n' "$2"; fi
}
limited() {
  echo "GraphQL: API rate limit already exceeded for user ID 1." >&2
  exit 1
}
body_arg() { # destination file; copies the file named by a body=@<path> argument
  local a
  for a in "${@:2}"; do [[ "${a}" == body=@* ]] && cp "${a#body=@}" "$1"; done
  return 0
}
case "${args}" in
*" api graphql "*)
  [[ -f "${d}/gql_exhausted" ]] && limited
  issue=""
  for a in "$@"; do [[ "${a}" == i=I_* ]] && issue="${a#i=I_}"; done
  [[ -f "${d}/link_noop" ]] || echo "${issue}" >>"${d}/pending"
  echo '{"data":{"addCloseIssueReferences":{"issue":{"number":'"${issue}"'}}}}'
  ;;
*" pr view "*"--web"*)
  [[ -f "${d}/web_fail" ]] && {
    echo "could not open a browser" >&2
    exit 1
  }
  ;;
*" pr view "*"closingIssuesReferences"*)
  [[ -f "${d}/gql_exhausted" ]] && limited
  lag="$(read_or lag 0)"
  if [[ "${lag}" -gt 0 ]]; then
    echo $((lag - 1)) >"${d}/lag"
  elif [[ -f "${d}/pending" ]]; then
    cat "${d}/pending" >>"${d}/refs"
    rm -f "${d}/pending"
  fi
  [[ ! -f "${d}/refs" ]] || printf '%s\n' "$(<"${d}/refs")"
  ;;
*" pr create "* | *" pr edit "* | *" pr view "* | *" issue view "* | *" repo view "*) limited ;;
*" api installation/repositories"*)
  [[ -f "${d}/app" ]] || {
    echo "gh: You must authenticate with an installation access token in order to list repositories. (HTTP 403)" >&2
    exit 1
  }
  echo '{"total_count":1}'
  ;;
*" api user "*)
  [[ -f "${d}/user_fail" || -f "${d}/app" ]] && {
    echo "gh: Resource not accessible by integration (HTTP 403)" >&2
    exit 1
  }
  echo me
  ;;
*" api -X POST "*"/pulls "*)
  if [[ -f "${d}/create_fail" ]]; then
    echo '{"message":"Validation Failed","errors":[{"message":"A pull request already exists for o:x."}]}'
    echo "gh: Validation Failed (HTTP 422)" >&2
    exit 1
  fi
  body_arg "${d}/created_body" "$@"
  printf '7\thttps://github.com/o/r/pull/7\n'
  ;;
*" api -X PATCH "*"/pulls/"*) body_arg "${d}/edited_body" "$@" ;;
*" api -X PATCH "*"/issues/"*)
  [[ -f "${d}/meta_fail" ]] && {
    echo "gh: Validation Failed (HTTP 422)" >&2
    exit 1
  }
  printf '%s\n' "$*" >"${d}/meta"
  ;;
*" api "*"/pulls/"*)
  case "${args}" in
  *".base.ref"*) read_or base main ;;
  *".body"*) cat "${d}/body" ;;
  *)
    [[ -f "${d}/pr_view_fail" ]] && {
      echo "gh: Not Found (HTTP 404)" >&2
      exit 1
    }
    case "${args}" in
    *".mergeable"*)
      if [[ -f "${d}/mergeable" ]]; then
        # The first answer goes, unless it is the last one.
        { IFS= read -r answer && rest="$(cat)"; } <"${d}/mergeable"
        printf '%s\n' "${answer}"
        [[ -z "${rest}" ]] || printf '%s\n' "${rest}" >"${d}/mergeable"
      else
        echo true
      fi
      ;;
    *) echo PR_7 ;;
    esac
    ;;
  esac
  ;;
*" api "*"/issues/"*)
  for a in "$@"; do [[ "${a}" == repos/*/issues/* ]] && n="${a##*/}"; done
  if [[ -f "${d}/missing" && $'\n'"$(<"${d}/missing")"$'\n' == *$'\n'"${n}"$'\n'* ]]; then
    echo "gh: Not Found (HTTP 404)" >&2
    exit 1
  elif [[ -f "${d}/subs_fail" ]]; then
    echo "HTTP 502: Bad Gateway" >&2
    exit 1
  fi
  printf 'I_%s\t%s\n' "${n}" "$(read_or "open.${n}" 0)"
  ;;
*" api repos/"*) printf '%s\to\n' "$(read_or default main)" ;;
*)
  echo "stub gh: unexpected call: $*" >&2
  exit 99
  ;;
esac
