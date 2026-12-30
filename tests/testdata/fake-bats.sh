#!/bin/sh
# A bats that reports FAKE_BATS_VERSION as its version and otherwise runs the real one, REAL_BATS.
[ "$1" = --version ] && {
  echo "Bats ${FAKE_BATS_VERSION}"
  exit 0
}
exec "${REAL_BATS}" "$@"
