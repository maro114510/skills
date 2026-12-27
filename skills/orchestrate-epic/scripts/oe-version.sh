#!/usr/bin/env bash
# oe version log
#
# Runs one oe subcommand, then appends one line to the version log on the host when the subcommand exits,
# so the owner can find afterwards which installed version each command ran, as Run version under Decisions
# in docs/design/orchestrate-epic.md says. Only the dispatcher oe runs it, and no oe command reads the log.
# oe wait polls through oe-ready.sh itself, so its polls append no line.
#
# Usage
#
#   oe-version.sh ready|wait|start|end|question|hold|verdict <the subcommand's arguments>
#
# - The log is versions.log in the directory log_root in oe-config.sh prints. Outside a clone there is no such
#   directory, so nothing is read and no line is written.
# - The subcommand is sourced, so it keeps this process, its stdin, its output, and the way a signal ends it.
# - The line is written when the subcommand calls exit in its main shell or ends. A command that a signal kills, or
#   that Bash itself aborts, leaves no line, because its exit status is not known while it still runs.
# - oe start with invalid arguments creates nothing, so it leaves its line only when the log's directory already exists.
# - Nothing here changes the subcommand's output or exit status. Whatever fails is named in failed, and a line that
#   cannot be written is dropped.
# - Reading the install record and the harness's version starts with the subcommand and runs beside it, so a
#   subcommand waits only for what is left of them when it exits. oe start waits for them before it writes the
#   working marker, so its line names what was installed before the agent launched. oe wait reads them when it
#   returns, because an install can happen while it waits.
#
# The line is one JSON object, appended with one write call. A field with no value is null.
#
# | Field | Holds | On |
# |---|---|---|
# | format | 1 | Every line |
# | time | When the command exited, in UTC | Every line |
# | command | The subcommand | Every line |
# | status | Its exit status | Every line |
# | repo | <owner/repo>, or null when the arguments were invalid | Every line |
# | session | The session ID the harness set, as harness_session_id in oe-config.sh reads it | Every line |
# | harness, harness_version | The harness session_harness in oe-config.sh finds, and the first line of its --version | Every line |
# | commit | The resolved commit of the install record's entry that owns oe's directory | Every line |
# | tree | matches, or why the tree gives no run version, in the next table | Every line |
# | instructions | A hash of the files the harness loads as user-wide instructions, as instruction_files finds them | Every line |
# | failed | Each external command that failed or gave no answer in version_limit seconds, 5, with its cause | Every line |
# | issue | The Issue | start, end, question, hold, verdict |
# | start | The start ID, for question and verdict the one their worktree records | start, end, question, verdict |
# | role, reason | The role, and the reason an Owner was given | start |
# | ended | How the agent ended, as oe end was told; none when no agent started | end |
# | epic, lines | The Epic, and each output line's issue, action, and reason, or null when the command printed none | ready, wait |
#
# | tree | Means, for the directories the record lists under oe's entry next to oe's own |
# |---|---|
# | matches | Every one is on disk and matches the record |
# | missing | One is not on disk |
# | differs | One differs from the record |
# | not-compared | The listing did not compare one |
# | no-record | No entry with a resolved commit owns oe's directory |
# | listing-failed | The listing did not run, gave no answer in time, or was unreadable |
#
# Each reason is cut at its first line break, written as \n in oe ready's output, and to 200 bytes.
#
# OE_VERSION_LIMIT replaces version_limit for tests.
# shellcheck disable=SC2329 # the subcommand, sourced at the end, calls exit and version_read
set -uo pipefail

version_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${version_dir}/oe-config.sh"

version_command="$1"
shift
version_limit="${OE_VERSION_LIMIT:-5}"
version_reading=""
version_install=""
version_program=""

# The subcommand sets these, and the line reads them. An exported variable of the caller must not stand in for one.
repo="" epic="" n="" start_id="" role="" reason="" ended="" out="" current=""

# Runs a command for at most version_limit seconds in a process group of its own, and exits 124 when it took longer.
# The whole group is stopped, because apm and the harnesses can start processes that would keep the output open.
version_bounded() {
  perl -e '
    my $limit = shift;
    my $pid = fork;
    exit 127 unless defined $pid;
    if (!$pid) { setpgrp(0, 0); exec @ARGV; exit 127 }
    setpgrp($pid, $pid);
    $SIG{ALRM} = sub { kill KILL => -$pid; waitpid $pid, 0; exit 124 };
    alarm $limit;
    waitpid $pid, 0;
    my $status = $?;
    alarm 0;
    kill KILL => -$pid;
    exit($status & 127 ? 128 + ($status & 127) : $status >> 8);
  ' "${version_limit}" "$@" </dev/null 2>/dev/null
}

# Prints a failed entry for command $1, which ended with status $2 or, for status 0, printed something unreadable.
version_failure() {
  local cause="exit status $2"
  case "$2" in
  0) cause="unreadable output" ;;
  124) cause="no answer in ${version_limit} seconds" ;;
  127) cause="cannot be run" ;;
  esac
  jq -nc --arg command "$1" --arg cause "${cause}" '{command: $command, cause: $cause}'
}

# Prints {commit, tree, failed} for the tree oe runs from, read from the install manager's own listing.
version_read_install() {
  local listing rc own rows
  listing="$(version_bounded apm list -g -f json)" && rc=0 || rc=$?
  # Every directory a record entry owns, with its path resolved, because the listing may name it through a link.
  # The last part of a missing directory's path cannot be resolved, so only its parent is.
  if ((rc != 0)) || ! rows="$(jq -er '.items | arrays | (.[] | . as $item | .locations[]
      | select($item.source.package != null)
      | [.path, $item.source.package, $item.source.locked.commit // "", .evidence.present, .evidence.content] | @tsv), ""' \
    <<<"${listing}" | perl -MCwd=abs_path -MFile::Basename -F'\t' -lane '
      next if @F < 5;
      my $real = -e $F[0] ? abs_path($F[0]) : (abs_path(dirname($F[0])) // "") . "/" . basename($F[0]);
      print join "\t", $real, dirname($real), @F[1..4]')"; then
    jq -nc --argjson failed "$(version_failure "apm list -g -f json" "${rc}")" '{commit: null, tree: "listing-failed", failed: $failed}'
    return
  fi
  own="$(cd "${version_dir}/.." && pwd -P)"
  jq -nc --arg own "${own}" --arg rows "${rows}" '
    [$rows | split("\n")[] | select(. != "") | split("\t")
      | {path: .[0], parent: .[1], package: .[2], commit: .[3], present: .[4], content: .[5]}] as $dirs
    | ([$dirs[] | select(.path == $own and .commit != "")] | first) as $entry
    | if $entry == null then {commit: null, tree: "no-record"}
      else [$dirs[] | select(.package == $entry.package and .parent == $entry.parent)] as $tree
        | {commit: $entry.commit, tree: (
            if any($tree[]; .present == "no" or .content == "missing") then "missing"
            elif any($tree[]; .content == "modified") then "differs"
            elif any($tree[]; .present != "yes" or .content != "matches") then "not-compared"
            else "matches" end)}
      end'
}

# Prints {version, failed} for harness command $1.
version_read_program() {
  local text rc
  text="$(version_bounded "$1" --version)" && rc=0 || rc=$?
  if ((rc != 0)) || [[ -z "${text}" ]]; then
    jq -nc --argjson failed "$(version_failure "$1 --version" "${rc}")" '{version: null, failed: $failed}'
  else
    jq -nc --arg text "${text}" '{version: ($text | split("\n")[0])}'
  fi
}

# Starts both reads beside the subcommand. Each answers on a descriptor instead of in a file, so a command that is
# killed leaves nothing on disk, and oe start already closes every descriptor up to 9 for its watcher.
version_begin() {
  [[ -z "${version_reading}" ]] || return 0
  version_reading=1
  exec 6< <(exec 2>/dev/null && version_read_install)
  exec 7< <(exec 2>/dev/null && [[ -n "${version_harness}" ]] && version_read_program "${version_harness}")
}

# Waits for both reads, once. The time limit covers a process that left its group and still holds the descriptor.
version_read() {
  [[ -n "${version_log}" && -z "${version_install}" ]] || return 0
  version_begin
  IFS= read -r -t $((version_limit + 1)) version_install <&6 ||
    version_install="{\"failed\": $(version_failure "apm list -g -f json" 124)}"
  if [[ -n "${version_harness}" ]]; then
    IFS= read -r -t $((version_limit + 1)) version_program <&7 ||
      version_program="{\"failed\": $(version_failure "${version_harness} --version" 124)}"
  fi
  exec 6<&- 7<&-
}

# Prints the files harness $1 loads as user-wide instructions, one per line. A file they import, OpenCode's
# instructions setting, and what an administrator installs for every user are not among them.
instruction_files() {
  local claude="${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}" opencode="${XDG_CONFIG_HOME:-${HOME:-}/.config}/opencode/AGENTS.md"
  case "$1" in
  claude)
    printf '%s\n' "${claude}/CLAUDE.md"
    find -L "${claude}/rules" -type f -name '*.md' | LC_ALL=C sort
    ;;
  opencode) if [[ -f "${opencode}" ]]; then printf '%s\n' "${opencode}"; else printf '%s\n' "${claude}/CLAUDE.md"; fi ;;
  dsh) printf '%s\n' "${DSH_HOME:-${HOME:-}/.dsh}/AGENTS.md" "${DSH_AGENTS_HOME:-${HOME:-}/.agents}/AGENTS.md" ;;
  esac
}

# Prints one hash of the names and contents of the files instruction_files prints for harness $1.
instruction_hash() {
  local file
  instruction_files "$1" | while IFS= read -r file; do
    [[ -f "${file}" ]] || continue
    printf '%s %s\n' "$(git hash-object --no-filters -- "${file}")" "${file##*/}"
  done | git hash-object --stdin
}

# Appends the line for exit status $1.
version_append() {
  local start="${start_id}" printed="" instructions="" gitdir
  [[ ! -e "${version_log}" || -f "${version_log}" ]] || return 0
  version_read
  case "${version_command}" in
  question | verdict)
    gitdir="$(git rev-parse --absolute-git-dir)" && [[ -f "${gitdir}/oe-start-id" ]] && start="$(<"${gitdir}/oe-start-id")"
    ;;
  ready) (($1 != 0)) || printed="${out}" ;;
  wait) (($1 != 0 && $1 != 5)) || printed="${current}" ;;
  *) ;;
  esac
  [[ -z "${version_harness}" ]] || instructions="$(instruction_hash "${version_harness}")"
  # oe start with invalid arguments creates nothing on the host, not even this directory.
  [[ "${version_command}" == start && "$1" == 2 ]] || mkdir -p "${version_log%/*}" || return 0
  # Bash and jq split a long line over several writes, and two commands can append at once, so perl writes it.
  jq -nc --arg command "${version_command}" --argjson status "$1" --arg repo "${repo}" --arg epic "${epic}" --arg n "${n}" \
    --arg start "${start}" --arg role "${role}" --arg reason "${reason}" --arg ended "${ended}" --arg printed "${printed}" \
    --arg session "$(harness_session_id)" --arg harness "${version_harness}" --arg instructions "${instructions}" \
    --argjson install "${version_install:-null}" --argjson program "${version_program:-null}" '
    def value: if . == "" then null else . end;
    def number: if test("^[1-9][0-9]*$") then tonumber else null end;
    def first_line($end): split($end)[0] // "";
    def cut: first_line("\n") | first_line("\r") | first_line("\\n") | .[0:200] | until(utf8bytelength <= 200; .[:-1]);
    {format: 1, time: (now | todate), command: $command, status: $status,
      repo: ($repo | if test("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$") then . else null end),
      session: ($session | value), harness: ($harness | value), harness_version: $program.version,
      commit: $install.commit, tree: ($install.tree // "listing-failed"), instructions: ($instructions | value),
      failed: [$install.failed, $program.failed | values]}
    + if $command == "ready" or $command == "wait" then
        {epic: ($epic | number), lines: (if $status == 0 or $status == 5 then
          [$printed | split("\n")[] | select(. != "") | split("\t") | {issue: (.[0] | number), action: .[1], reason: (.[2] | cut)}]
          else null end)}
      else {issue: ($n | number)}
        + if $command == "hold" then {} else {start: ($start | value)} end
        + if $command == "start" then {role: ($role | value), reason: ($reason | cut | value)} else {} end
        + if $command == "end" then {ended: ($ended | value)} else {} end
      end' | perl -e '
    local $/;
    my $line = <STDIN>;
    exit 1 unless length $line;
    open my $log, ">>", $ARGV[0] or exit 1;
    syswrite $log, $line;
  ' "${version_log}"
}

# Shadows the builtin for the subcommand, which calls exit wherever it ends early. An EXIT trap would not do: Bash
# also runs it when a signal kills the shell, where the exit status is unknown and waiting would delay the death.
# A subshell only leaves itself, so its exit writes nothing.
exit() {
  local status="${1:-$?}"
  if ((BASH_SUBSHELL == 0)) && [[ -n "${version_log}" ]]; then
    version_append "${status}" >/dev/null 2>&1
  fi
  builtin exit "${status}"
}

version_log="$(log_root 2>/dev/null)" && version_log="${version_log}/versions.log" || version_log=""
version_harness="$(session_harness 2>/dev/null)" || version_harness=""
[[ -z "${version_log}" || "${version_command}" == wait ]] || version_begin

# shellcheck disable=SC1090 # each subcommand is checked on its own
source "${version_dir}/oe-${version_command}.sh" "$@"
exit
