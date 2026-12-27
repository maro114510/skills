# shellcheck shell=bash
# Helpers that keep the version log's external commands away from the real host.

# Puts in directory $1 an apm that prints the listing in the file FAKE_APM_LISTING names, or one with no items,
# after FAKE_APM_DELAY seconds, and each harness command $1 does not hold yet, which reports a fixed version.
fake_version_commands() {
  local name
  cat >"$1/apm" <<'SH'
#!/usr/bin/env bash
[[ "$*" == "list -g -f json" ]] || exit 2
sleep "${FAKE_APM_DELAY:-0}"
[[ -z "${FAKE_APM_LISTING:-}" ]] || exec cat "${FAKE_APM_LISTING}"
printf '{"items": []}\n'
SH
  chmod +x "$1/apm"
  for name in claude opencode dsh; do
    [ ! -e "$1/${name}" ] || continue
    printf '#!/usr/bin/env bash\necho "9.8.7 (fake)"\n' >"$1/${name}"
    chmod +x "$1/${name}"
  done
}
