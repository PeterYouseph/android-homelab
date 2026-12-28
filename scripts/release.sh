#!/usr/bin/env bash
# ==============================================================================
# Semantic Versioning Release Helper
# Bumps VERSION, updates README badge and CHANGELOG.md, commits, and tags vX.Y.Z.
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

NEW_VERSION="${1:-}"
if ! [[ "${NEW_VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Usage: $0 <X.Y.Z>" >&2
  exit 1
fi

if [ -n "$(git status --porcelain)" ]; then
  echo "Error: Working tree is dirty. Commit or stash changes before releasing." >&2
  exit 1
fi

if git rev-parse "v${NEW_VERSION}" >/dev/null 2>&1; then
  echo "Error: Tag v${NEW_VERSION} already exists." >&2
  exit 1
fi

TODAY="$(date +%Y-%m-%d)"
OLD_VERSION="$(tr -d '[:space:]' < VERSION)"

echo "${NEW_VERSION}" > VERSION
sed -i "s/version-${OLD_VERSION}-/version-${NEW_VERSION}-/g" README.md

if ! grep -Fq "## [${NEW_VERSION}]" CHANGELOG.md; then
  sed -i "s/^## \[Unreleased\]$/## [Unreleased]\n\n## [${NEW_VERSION}] - ${TODAY}/" CHANGELOG.md
fi

./scripts/validate.sh

git add VERSION README.md CHANGELOG.md
git commit -m "chore(release): bump version to v${NEW_VERSION}"
git tag -a "v${NEW_VERSION}" -m "Release v${NEW_VERSION}"

echo "Released v${NEW_VERSION} successfully."
