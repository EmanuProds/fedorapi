#!/usr/bin/env bash
# LSPs via bun (a pedido do usuário, dez/2026): os language servers que a
# máquina usa em ~/.bun/bin mas que NÃO existem em repo Fedora/COPR —
# bash, html/css/json/eslint (vscode-langservers-extracted), tailwind,
# vtsls (TypeScript/Vue), GitHub Actions e YAML. A regra "LSPs via repo,
# nada via mise" vale; esses especificamente não têm pacote em repo,
# então o caminho é bun (igual à máquina).
#
# Instala system-wide via BUN_INSTALL=/usr/local: os binários vão para
# /usr/local/bin (já no PATH de todo usuário) em vez do ~/.bun do root de
# build. Requer o bun (instalado pelo 05-bun.sh). FAIL-SOFT.

set -uo pipefail

echo "=== fedorapi LSPs via bun ==="

if ! command -v bun >/dev/null 2>&1; then
  echo "WARN: bun ausente (05-bun.sh não rodou?) — LSPs pulados" >&2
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

if BUN_INSTALL=/usr/local bun install -g "${PKGS[@]}"; then
  echo "LSPs instalados via bun (binários em /usr/local/bin)"
else
  echo "WARN: bun install -g dos LSPs falhou — ver log do build" >&2
fi
exit 0