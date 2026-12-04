#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "${script_dir}/.." && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${script_dir}/agent-frontmatter.sh"

status=0
count=0
for agent_path in "${repo_root}"/agents/*.md; do
  [[ -f "${agent_path}" ]] || continue
  count=$((count + 1))
  agent_name="${agent_path##*/}"
  while IFS= read -r key; do
    printf 'agents/%s: non-portable frontmatter key "%s"\n' "${agent_name}" "${key}" >&2
    status=1
  done < <(nonportable_agent_keys "${agent_path}")
done

if [[ "${status}" -ne 0 ]]; then
  printf 'portable agents may only use: %s\n' "${PORTABLE_AGENT_KEYS// /, }" >&2
fi

# Skills must resolve their own files from the harness-provided base directory,
# not from a Claude Code-only install location.
skills_dir="${repo_root}/skills"
if [[ -d "${skills_dir}" ]]; then
  grep_status=0
  # The patterns are literal text to match, not paths to expand.
  # shellcheck disable=SC2016,SC2088
  hits="$(grep -rnF -e '~/.claude' -e '$HOME/.claude' -e '${HOME}/.claude' "${skills_dir}")" || grep_status=$?
  if [[ "${grep_status}" -eq 0 ]]; then
    printf '%s\n' "${hits}" | sed "s|^${repo_root}/||" >&2
    printf '%s\n' 'skills must not hard-code ~/.claude paths; resolve files from the skill base directory' >&2
    status=1
  elif [[ "${grep_status}" -ne 1 ]]; then
    printf 'grep failed while scanning skills/ (exit %s)\n' "${grep_status}" >&2
    status=1
  fi

  # APM deploys only skill directories, so a path out to skills/shared/ does not resolve there.
  grep_status=0
  hits="$(grep -rnE -e '\.\./shared/' -e '<skills-root>/shared/' "${skills_dir}")" || grep_status=$?
  hits="$(printf '%s\n' "${hits}" | grep -v -e '^$' -e "^${skills_dir}/shared/" || true)"
  if [[ "${grep_status}" -eq 0 && -n "${hits}" ]]; then
    printf '%s\n' "${hits}" | sed "s|^${repo_root}/||" >&2
    printf '%s\n' 'skills must not reach skills/shared/ from outside their own directory; link the shared file into the skill and read the link' >&2
    status=1
  elif [[ "${grep_status}" -gt 1 ]]; then
    printf 'grep failed while scanning skills/ for shared paths (exit %s)\n' "${grep_status}" >&2
    status=1
  fi
fi

# Only a Claude Code plugin install puts the repository's bin/ on PATH, and APM never deploys it.
if [[ -e "${repo_root}/bin" ]]; then
  find "${repo_root}/bin" -mindepth 1 | sed "s|^${repo_root}/||" >&2
  printf '%s\n' 'skills must not rely on bin/; put the script in skills/shared/ and link it into each skill that runs it' >&2
  status=1
fi

if [[ "${status}" -ne 0 ]]; then
  exit 1
fi

printf 'agent portability OK (%s agent file(s); skills free of ~/.claude and out-of-skill shared paths; no bin/)\n' "${count}"
