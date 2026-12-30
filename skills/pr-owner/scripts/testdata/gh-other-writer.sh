#!/usr/bin/env bash
# orchestrate-epic's fake gh, except that another writer appends a line to the body of pull request 15 right after each of its first
# WRITER_READS reads. READS names the file that counts the reads.
"${BASH}" "${OE_FAKE_GH}" "$@" || exit
[[ "$*" == "api repos/o/r/pulls/15 --jq"* ]] || exit 0
echo read >>"${READS}"
count="$(grep -c read "${READS}")"
[[ "${count}" -le "${WRITER_READS}" ]] || exit 0
jq --arg line "Other writer ${count}" '.issues[0].pull_requests[0].body += "\n" + $line' "${OE_GITHUB}" >"${OE_GITHUB}.new"
mv "${OE_GITHUB}.new" "${OE_GITHUB}"
