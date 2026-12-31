#!/bin/bash
# A stand-in for a command a skill feeds a text to. It saves in the file SAVED the text that --body-file, or -i for mmdc, names,
# or stdin when it names none or `-`.
file=-
while [[ $# -gt 0 ]]; do
  [[ "$1" == --body-file || "$1" == -i ]] && file="$2"
  shift
done
cat -- "${file}" >"${SAVED}"
