#!/bin/sh
# One stand-in for every agent CLI. It answers the help probes that describe.sh and self-review.sh run before the session,
# and records the argv, the OpenCode config, and the DSH overlay that the session was launched with, in files named after CAPTURE.
case "$*" in
"run --help")
  echo '      --standalone   run in a private server'
  exit 0
  ;;
"--help")
  echo '      --patch <path>  extra patch-list overlay'
  exit 0
  ;;
esac
printf '%s\n' "$@" >"${CAPTURE}.args"
printf '%s' "${OPENCODE_CONFIG_CONTENT:-}" >"${CAPTURE}.config"
p=
for a; do
  [ "${p}" = --patch ] && cp "${a}" "${CAPTURE}.pin"
  p="${a}"
done
cat >/dev/null
echo "REVIEW_VERDICT: none"
