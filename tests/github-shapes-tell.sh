#!/usr/bin/env bash
# Opens an Issue that tells the owner that the weekly tests/github-shapes.sh failed, unless one is open already.
# Usage: tests/github-shapes-tell.sh <owner/repo> <URL of the failed run>
#
# Only an Issue the workflow's own bot opened counts as open already, since anyone may open one with the same title in a public repository.
set -euo pipefail

repo="$1"
run="$2"
title="The weekly check of the fake GitHub failed"

issues="$(gh api "repos/${repo}/issues?state=open&creator=github-actions%5Bbot%5D&per_page=100")"
open="$(jq -r --arg title "${title}" '[.[] | select(.title == $title) | .html_url] | first // empty' <<<"${issues}")"
if [[ -n "${open}" ]]; then
  echo "Already open: ${open}"
  exit 0
fi

gh issue create --repo "${repo}" --assignee "${repo%%/*}" --title "${title}" --body "The shell suites run against a fake GitHub. The weekly comparison of its answers with the real ones did not pass, so the suites may pass while the scripts fail in real use.

[The failed run](${run}) says why.

Close this Issue once a run passes. While it is open, no second one is opened."
