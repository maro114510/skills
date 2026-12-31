#!/usr/bin/env bash
# A stand-in for apm that prints the listing in the file FAKE_APM_LISTING names, or one with no items, after
# FAKE_APM_DELAY seconds. It adds a line to the file FAKE_APM_CALLS names, when that is set.
[[ -z "${FAKE_APM_CALLS:-}" ]] || echo "$*" >>"${FAKE_APM_CALLS}"
[[ "$*" == "list -g -f json" ]] || exit 2
sleep "${FAKE_APM_DELAY:-0}"
[[ -z "${FAKE_APM_LISTING:-}" ]] || exec cat "${FAKE_APM_LISTING}"
printf '{"items": []}\n'
