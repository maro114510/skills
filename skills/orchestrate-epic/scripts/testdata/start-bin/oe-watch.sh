#!/usr/bin/env bash
# Stands in for the watcher that oe-start.sh launches. FAKE_WATCHER says what it does:
#
# | FAKE_WATCHER | Does |
# |---|---|
# | unset | Writes its arguments and tokens under FAKE_START_DIR, takes the run record over as the watcher does, and exits |
# | exits | Exits before it takes the record over |
# | held | Never takes the record over, and runs until a test stops it |
case "${FAKE_WATCHER:-}" in
exits) exit 1 ;;
held) exec /bin/sleep 1000 ;;
*) ;;
esac
printf '%s\n' "$@" >"${FAKE_START_DIR:?}/watcher"
echo "GH_TOKEN=${GH_TOKEN-unset} OE_BOT_ID=${OE_BOT_ID-unset}" >"${FAKE_START_DIR}/env"
echo "the watcher ran"
rm "$7/owner"
