#!/bin/sh
# A stand-in for a reviewer CLI: runs the commands in FAKE_REVIEWER with its own arguments.
# It is tracked, and linked under each CLI's name, because macOS checks every new executable at its first start.
eval "${FAKE_REVIEWER}"
