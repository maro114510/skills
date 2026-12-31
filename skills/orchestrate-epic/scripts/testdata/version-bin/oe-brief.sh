#!/usr/bin/env bash
# The oe brief of a test of the version log, where only the lines that oe start leaves matter.
exec bash "${BASH_SOURCE[0]%/*}/stand-in" brief "$@"
