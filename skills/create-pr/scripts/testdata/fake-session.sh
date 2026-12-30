#!/bin/sh
# A stand-in for a harness CLI or a script beside describe.sh: runs the commands in the file in FAKES named for it, with its own
# arguments. It is tracked, and linked under each name, because macOS checks every new executable at its first start.
# shellcheck source=/dev/null
. "${FAKES}/${0##*/}"
