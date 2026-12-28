# Contributing & Versioning

Contributions, vendor-specific guides, and module improvements are welcome!

## Workflow

1. Fork or create a short-lived branch (`feat/...`, `fix/...`, `docs/...`).
2. Follow [Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/) (`feat:`, `fix:`, `docs:`, `ops:`, `refactor:`, `chore:`).
3. Run `./scripts/validate.sh` before committing (CI runs the same suite plus `shellcheck`).

## Scripting Standards

- **Bash (`*.sh`):** `#!/usr/bin/env bash` (or Termux bash shebang for boot hooks) with `set -euo pipefail`, idempotent execution, zero hardcoded IPs/usernames/secrets.
- **Python (`*.py`):** Python 3 stdlib only for `homelab-central.py`, zero `shell=True` subprocess calls, pass `python3 -m py_compile`.
- **PowerShell (`*.ps1`):** `$ErrorActionPreference = 'Stop'`, CRLF line endings per `.editorconfig`.

## Semantic Versioning

Releases follow [SemVer 2.0.0](https://semver.org/spec/v2.0.0.html) and [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/), automated via `./scripts/release.sh <X.Y.Z>`.
