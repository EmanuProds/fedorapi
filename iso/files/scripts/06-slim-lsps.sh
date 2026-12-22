#!/usr/bin/env bash
# LSPs via bun (user request): the language servers the machine uses that
# do NOT exist in any Fedora repo/COPR — bash, html/css/json/eslint
# (vscode-langservers-extracted), tailwind, vtsls (TypeScript/Vue),
# GitHub Actions and YAML. The "LSPs via repo, nothing via mise" rule
# stands; these specific ones have no repo package, so the path is bun.
#
# Installs system-wide via BUN_INSTALL=/usr: the binaries land in
# /usr/bin (already on every user's PATH) instead of the build root's
# ~/.bun. Requires bun (installed by 05-bun.sh — but bun is NOT in the
# slim package list, so this script checks and fails soft).
# NOTE: bun is NOT a packaged RPM in fedorapi-slim. If bun is missing,
# LSPs are skipped (fail-soft).

set -uo pipefail

echo "=== fedorapi-slim LSPs via bun ==="

if ! command -v bun >/dev/null 2>&1; then
  echo "WARN: bun missing — LSPs skipped (bun is not in the slim package set)"
  exit 0
fi

PKGS=(
  bash-language-server
  vscode-langservers-extracted
  @tailwindcss/language-server
  @vtsls/language-server
  gh-actions-language-server
  yaml-language-server
)

if BUN_INSTALL=/usr bun install -g "${PKGS[@]}"; then
  echo "LSPs installed via bun (binaries in /usr/bin)"
else
  echo "WARN: bun install -g of the LSPs failed — see build log" >&2
fi
exit 0
