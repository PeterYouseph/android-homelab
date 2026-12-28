#!/usr/bin/env bash
# ==============================================================================
# Repository Validation Suite (also executed in GitHub Actions CI)
# Verifies Bash/Python syntax, executable bits, ShellCheck (when installed),
# SemVer/Changelog sync, internal Markdown links, and secret/privacy hygiene.
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

ERRORS=0
fail() {
  printf '[FAIL] %s\n' "$*" >&2
  ERRORS=$((ERRORS + 1))
}
pass() {
  printf '[OK]   %s\n' "$*"
}

echo "==> Running android-homelab validation suite..."

# 1. Bash syntax and executable bit checks
while IFS= read -r -d '' script_file; do
  if bash -n "${script_file}"; then
    pass "Bash syntax valid: ${script_file}"
  else
    fail "Bash syntax error: ${script_file}"
  fi
  if [ -x "${script_file}" ]; then
    pass "Executable bit set: ${script_file}"
  else
    fail "Missing executable permission (+x): ${script_file}"
  fi
done < <(find scripts -type f -name '*.sh' -print0 | sort -z)

# 2. Python syntax and executable bit checks
while IFS= read -r -d '' py_file; do
  if python3 -m py_compile "${py_file}"; then
    pass "Python syntax valid: ${py_file}"
  else
    fail "Python syntax error: ${py_file}"
  fi
  if [ -x "${py_file}" ]; then
    pass "Executable bit set: ${py_file}"
  else
    fail "Missing executable permission (+x): ${py_file}"
  fi
done < <(find scripts -type f -name '*.py' -print0 | sort -z)

# Optional ShellCheck lint (enabled in GitHub Actions CI)
if command -v shellcheck >/dev/null 2>&1; then
  if find scripts -type f -name '*.sh' -exec shellcheck -x {} +; then
    pass "shellcheck passed on all Bash scripts"
  else
    fail "shellcheck reported issues"
  fi
else
  echo "[INFO] shellcheck not installed locally; skipped optional lint (runs in CI)."
fi

# 3. SemVer & Changelog consistency
if [ ! -f VERSION ]; then
  fail "VERSION file missing"
else
  VER="$(tr -d '[:space:]' < VERSION)"
  if [[ "${VER}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    pass "VERSION is valid SemVer: ${VER}"
  else
    fail "VERSION '${VER}' is not valid SemVer (X.Y.Z)"
  fi

  if grep -Fq "## [${VER}]" CHANGELOG.md; then
    pass "CHANGELOG.md contains section for ${VER}"
  else
    fail "CHANGELOG.md missing section '## [${VER}]'"
  fi

  if grep -Fq "version-${VER}-" README.md; then
    pass "README.md version badge matches ${VER}"
  else
    fail "README.md version badge does not match ${VER}"
  fi
fi

# 4. Required files check
REQUIRED_FILES=(
  ".editorconfig"
  ".env.example"
  ".gitignore"
  ".gitmessage"
  ".github/workflows/validate.yml"
  "CHANGELOG.md"
  "CONTRIBUTING.md"
  "LICENSE"
  "Makefile"
  "README.md"
  "SECURITY.md"
  "VERSION"
  "docs/architecture.md"
  "docs/runbook.md"
  "docs/setup-guide.md"
  "docs/vendors.md"
  "docs/adr/ADR-001-termux-userspace-without-root.md"
  "docs/adr/ADR-002-battery-protection-and-thermal-watchdog.md"
  "docs/adr/ADR-003-cross-platform-usb-and-ssh-workflow.md"
  "docs/adr/ADR-004-homelab-central-and-tailscale-boot-automation.md"
  "scripts/provision-windows.ps1"
  "scripts/provision-unix.sh"
  "scripts/setup-node.sh"
)
for req in "${REQUIRED_FILES[@]}"; do
  if [ -s "${req}" ]; then
    pass "Required file present: ${req}"
  else
    fail "Missing or empty required file: ${req}"
  fi
done

# 5. Relative Markdown links check
while IFS= read -r -d '' md_file; do
  md_dir="$(dirname "${md_file}")"
  while IFS= read -r raw_link; do
    link_path="${raw_link%%#*}"
    [ -z "${link_path}" ] && continue
    case "${link_path}" in
      http://*|https://*|mailto:*) continue ;;
    esac
    if [ ! -e "${md_dir}/${link_path}" ]; then
      fail "Broken relative link in ${md_file}: ${raw_link}"
    fi
  done < <(grep -oE '\]\(([^)]+)\)' "${md_file}" | sed -E 's/^\]\((.*)\)$/\1/' || true)
done < <(find . -maxdepth 3 -name '*.md' -not -path './.git/*' -print0 | sort -z)
pass "Relative Markdown link check completed"

# 6. Secret & privacy hygiene
for pattern in ".env" "*.key" "*.pem" "*.apk" "backups/" "logs/" "downloads/"; do
  if grep -Fqx "${pattern}" .gitignore; then
    pass ".gitignore protects '${pattern}'"
  else
    fail ".gitignore missing required pattern '${pattern}'"
  fi
done

if [ -d .git ]; then
  if git ls-files --error-unmatch .env >/dev/null 2>&1; then
    fail "Secret file '.env' is tracked by Git!"
  else
    pass "'.env' is not tracked by Git"
  fi
  if git grep -nE 'BEGIN (OPENSSH|RSA|EC) PRIVATE KEY' -- ':!scripts/validate.sh' >/dev/null 2>&1; then
    fail "Possible private key material detected in tracked files!"
  else
    pass "No private keys detected in tracked files"
  fi
  if git grep -nE '(^|[^/a-zA-Z0-9_-])/home/[a-zA-Z0-9_-]+/|100\.71\.|192\.168\.100\.' -- ':!scripts/validate.sh' >/dev/null 2>&1; then
    fail "Possible hardcoded personal path or private IP detected in tracked files!"
  else
    pass "No hardcoded personal paths or private IPs detected"
  fi
fi

if [ "${ERRORS}" -gt 0 ]; then
  echo ""
  echo "Validation FAILED with ${ERRORS} error(s)." >&2
  exit 1
fi

echo ""
echo "All validation checks PASSED."
