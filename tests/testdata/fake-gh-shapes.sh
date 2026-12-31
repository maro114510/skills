#!/usr/bin/env bash
# Plays the real GitHub for tests/github-shapes.bats: the fake's own answers, each changed by the jq filter SHAPES_CHANGE.
# It answers the read of the recent merged pull requests with SHAPES_RECENT, by default the one that github-shapes-state.jq holds as the sample.
# With SHAPES_FAIL it fails as gh does instead, with that text on stderr.
if [[ -n "${SHAPES_FAIL:-}" ]]; then
  echo "${SHAPES_FAIL}" >&2
  exit 1
fi
if [[ "$*" == *"states: MERGED"* ]]; then
  checked='{"commit": {"statusCheckRollup": {"contexts": {"nodes": [{"__typename": "CheckRun"}, {"__typename": "CheckRun"}, {"__typename": "StatusContext"}]}}}}'
  sample="{\"number\": 1303, \"headRefName\": \"feat/issue-1223\", \"commits\": {\"totalCount\": 5, \"nodes\": [${checked}, ${checked}]}}"
  echo "{\"data\": {\"repository\": {\"pullRequests\": {\"nodes\": ${SHAPES_RECENT:-[${sample}]}}}}}"
  exit
fi
# The fake's cursors are plain positions.
args=("$@")
args=("${args[@]/#after=MQ/after=0}")
args=("${args[@]/#before=NQ/before=4}")
set -o pipefail
bash "${FAKE_GH}" "${args[@]}" | jq -c "${SHAPES_CHANGE:-.}"
