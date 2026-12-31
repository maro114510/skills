#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "${script_dir}/.." && pwd)"

targets=("$@")
if [[ "${#targets[@]}" -eq 0 || "${targets[0]}" == 'all' ]]; then
  targets=(claude opencode agent-skills)
fi

if ! command -v apm >/dev/null 2>&1; then
  printf 'apm CLI not found on PATH; install it from https://github.com/microsoft/apm\n' >&2
  exit 1
fi

work_root="$(mktemp -d)"
cleanup() { rm -rf "${work_root}"; }
trap cleanup EXIT

status=0
fail() {
  printf 'FAIL: %s\n' "$*" >&2
  status=1
}

# Every skill must arrive with its SKILL.md, or the harness never sees it.
check_skills() {
  local target="$1" deployed_skills="$2" source_body skill
  for source_body in "${repo_root}"/skills/*/SKILL.md; do
    skill="$(basename "$(dirname "${source_body}")")"
    [[ -f "${deployed_skills}/${skill}/SKILL.md" ]] || fail "[${target}] ${skill}/SKILL.md was not deployed"
  done
}

# A skill reads a file in skills/shared/ through a symlink inside the skill, since APM deploys only
# skill directories; each link must arrive as a regular file holding the shared file's content.
check_shared_links() {
  local target="$1" deployed_skills="$2" shared_root link shared rel deployed
  shared_root="$(realpath "${repo_root}/skills/shared")"
  while IFS= read -r link; do
    shared="$(realpath "${link}")"
    [[ "${shared}" == "${shared_root}/"* ]] || continue
    rel="${link#"${repo_root}/skills/"}"
    deployed="${deployed_skills}/${rel}"
    if [[ ! -e "${deployed}" ]]; then
      fail "[${target}] ${rel}, a link to skills/shared, was not deployed"
    elif [[ -L "${deployed}" || ! -f "${deployed}" ]]; then
      fail "[${target}] ${rel} was deployed as a link, not a regular file"
    elif ! cmp -s "${deployed}" "${shared}"; then
      fail "[${target}] ${rel} does not match skills/shared/${shared#"${shared_root}/"}"
    fi
  done < <(find "${repo_root}/skills" -type l -not -path "${repo_root}/skills/shared/*")
}

for target in "${targets[@]}"; do
  home_dir="${work_root}/${target}/home"
  project_dir="${work_root}/${target}/project"
  log_file="${work_root}/${target}/install.log"
  mkdir -p "${home_dir}" "${project_dir}"

  if ! (cd "${project_dir}" && HOME="${home_dir}" apm install "${repo_root}" -t "${target}") >"${log_file}" 2>&1; then
    fail "[${target}] apm install failed:"
    sed 's/^/  /' "${log_file}" >&2
    continue
  fi

  case "${target}" in
  claude)
    # APM 0.38.0 and later install a Claude Code plugin whole, instead of copying each skill to .claude/skills.
    deployed_skills="${project_dir}/.claude/skills"
    plugin_skills="${project_dir}/.agents/plugins/skills/skills"
    [[ -d "${plugin_skills}" ]] && deployed_skills="${plugin_skills}"
    check_skills "${target}" "${deployed_skills}"
    check_shared_links "${target}" "${deployed_skills}"
    ;;
  opencode | agent-skills)
    check_skills "${target}" "${project_dir}/.agents/skills"
    check_shared_links "${target}" "${project_dir}/.agents/skills"
    ;;
  *) fail "[${target}] unknown target (expected claude, opencode, or agent-skills)" ;;
  esac
done

if [[ "${status}" -ne 0 ]]; then
  exit 1
fi

printf 'APM portability OK (%s)\n' "${targets[*]}"
