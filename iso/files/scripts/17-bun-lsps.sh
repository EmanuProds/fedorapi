#!/usr/bin/env bash
# LSPs via bun (user request, Dec 2026): the language servers the
# machine uses in ~/.bun/bin that do NOT exist in any Fedora repo/COPR —
# bash, html/css/json/eslint (vscode-langservers-extracted), tailwind,
# vtsls (TypeScript/Vue), GitHub Actions and YAML. The "LSPs via repo,
# nothing via mise" rule stands; these specific ones have no repo
# package, so the path is bun (same as the machine).
#
# Installs system-wide via BUN_INSTALL=/usr: the binaries land in
# /usr/bin (already on every user's PATH) instead of the build root's
# ~/.bun. Requires bun (installed by 05-bun.sh). FAIL-SOFT.

set -uo pipefail

echo "=== fedorapi LSPs via bun ==="

if ! command -v bun >/dev/null 2>&1; then
  echo "WARN: bun missing (05-bun.sh did not run?) — LSPs skipped" >&2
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
