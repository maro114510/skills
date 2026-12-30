#!/usr/bin/env bash
# Plays the real GitHub for tests/github-shapes.bats: the fake's own answers, each changed by the jq filter SHAPES_CHANGE.
# With SHAPES_FAIL it fails as gh does instead, with that text on stderr.
if [[ -n "${SHAPES_FAIL:-}" ]]; then
  echo "${SHAPES_FAIL}" >&2
  exit 1
fi
# The fake's cursors are plain positions.
args=("$@")
args=("${args[@]/#after=MQ/after=0}")
args=("${args[@]/#before=NQ/before=4}")
set -o pipefail
bash "${FAKE_GH}" "${args[@]}" | jq -c "${SHAPES_CHANGE:-.}"
