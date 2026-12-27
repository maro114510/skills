#!/usr/bin/env bash
# Checks that every action and reusable workflow the workflows use is pinned to a full commit SHA, because a tag or branch can move.
# Usage: validate-action-pins.sh [<workflow directory>]
# Exit: 0 all pinned, 1 one is not, with its file and line, or no workflow was read.
set -uo pipefail

dir="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.github/workflows}"
# The one exception: the owner's own workflow, which fetches its script from the same branch, so a pin would fix only half of it.
allowed='maro114510/dotfiles/.github/workflows/reusable-issue-size.yml@main'

uses="$(grep -nHE "^[[:space:]]*(-[[:space:]]+)?[\"']?uses[\"']?[[:space:]]*:" "${dir}"/*.yml "${dir}"/*.yaml 2>/dev/null)"
[[ -n "${uses}" ]] || {
  echo "No uses: line found in ${dir}" >&2
  exit 1
}
status=0
while IFS= read -r line; do
  ref="$(sed -E "s/^[^:]*:[0-9]+:[^:]*:[[:space:]]*//; s/[[:space:]]+#.*$//; s/[[:space:]]*$//; s/^[\"']//; s/[\"']$//" <<<"${line}")"
  [[ "${ref}" == "${allowed}" || "${ref}" == ./* || "${ref}" =~ @([0-9a-f]{40}|[0-9a-f]{64})$ || "${ref}" =~ ^docker://.+@sha256:[0-9a-f]{64}$ ]] && continue
  echo "Not pinned to a commit SHA: ${line}" >&2
  status=1
done <<<"${uses}"
[[ "${status}" -ne 0 ]] || echo "action pins OK"
exit "${status}"
