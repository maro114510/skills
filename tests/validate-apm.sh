#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "${script_dir}/.." && pwd)"

targets=("$@")
if [[ "${#targets[@]}" -eq 0 || "${targets[0]}" == 'all' ]]; then
  targets=(claude codex opencode)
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

# Succeeds when the frontmatter of file $1 sets top-level key $2 to the plain value $3.
frontmatter_has() {
  awk -v want_key="$2" -v want_value="$3" '
    BEGIN { infront = 0; found = 0 }
    NR == 1 {
      if ($0 ~ /^---[[:space:]]*$/) infront = 1
      next
    }
    !infront { exit }
    /^---[[:space:]]*$/ { exit }
    {
      line = $0
      sub(/[[:space:]]+$/, "", line)
      if (line == want_key ": " want_value) found = 1
    }
    END { exit found ? 0 : 1 }
  ' "$1"
}

check_codex() {
  local project_dir="$1"

  # Codex ignores disable-model-invocation, so only agents/openai.yaml keeps a skill that sets it from
  # starting on its own. The SKILL.md key is the one declaration; every deployed policy file must match it.
  local source_body skill policy explicit
  for source_body in "${repo_root}"/skills/*/SKILL.md; do
    skill="$(basename "$(dirname "${source_body}")")"
    policy="${project_dir}/.agents/skills/${skill}/agents/openai.yaml"
    explicit=0
    if [[ -f "${policy}" ]] && grep -q '^policy:[[:space:]]*$' "${policy}" &&
      grep -Eq '^[[:space:]]+allow_implicit_invocation:[[:space:]]*false[[:space:]]*$' "${policy}"; then
      explicit=1
    fi
    if frontmatter_has "${source_body}" disable-model-invocation true; then
      if [[ ! -f "${policy}" ]]; then
        fail "[codex] ${skill} sets disable-model-invocation: true but has no agents/openai.yaml, so Codex may invoke it implicitly"
      elif [[ "${explicit}" -eq 0 ]]; then
        fail "[codex] ${skill}/agents/openai.yaml does not set policy.allow_implicit_invocation: false"
      fi
      if [[ ! -f "${project_dir}/.agents/skills/${skill}/SKILL.md" ]]; then
        fail "[codex] ${skill}/SKILL.md was not deployed under .agents/skills/"
      fi
    elif [[ "${explicit}" -eq 1 ]]; then
      fail "[codex] ${skill}/agents/openai.yaml sets allow_implicit_invocation: false, but its SKILL.md does not set disable-model-invocation: true"
    fi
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
    check_shared_links "${target}" "${deployed_skills}"
    ;;
  codex)
    check_codex "${project_dir}"
    check_shared_links "${target}" "${project_dir}/.agents/skills"
    ;;
  opencode)
    check_shared_links "${target}" "${project_dir}/.agents/skills"
    ;;
  *) fail "[${target}] unknown target (expected claude, codex, or opencode)" ;;
  esac
done

if [[ "${status}" -ne 0 ]]; then
  exit 1
fi

printf 'APM portability OK (%s)\n' "${targets[*]}"
