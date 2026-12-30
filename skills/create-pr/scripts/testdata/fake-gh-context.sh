#!/usr/bin/env bash
# A stand-in for gh in the tests of pr-context.sh, whose state files are in STUB_DIR:
# - default: repo default branch, main when absent
# - missing: issue numbers that do not exist
# - body.<n>: issue n's body, printed after its title when the call asks for the body
# Every GraphQL-backed subcommand fails on the rate limit, so every case runs with no GraphQL points left and only REST answers.
d="${STUB_DIR}"
case " $* " in
*" repo view "* | *" issue view "*)
  echo "GraphQL: API rate limit already exceeded for user ID 1." >&2
  exit 1
  ;;
*" api "*"repos/{owner}/{repo}/issues/"*)
  for a in "$@"; do [[ "${a}" == repos/*/issues/* ]] && n="${a##*/}"; done
  if grep -qx -- "${n}" "${d}/missing" 2>/dev/null; then
    echo "gh: Not Found (HTTP 404)" >&2
    exit 1
  fi
  echo "Title of ${n}"
  if [[ " $* " == *"body"* ]]; then
    cat "${d}/body.${n}" 2>/dev/null || echo
  fi
  ;;
*" api repos/{owner}/{repo} "*) cat "${d}/default" 2>/dev/null || echo main ;;
*) echo "unexpected gh $*" >&2 && exit 1 ;;
esac
