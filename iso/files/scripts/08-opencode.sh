#!/usr/bin/env bash
# Pacotes OpenCode na ISO: CLI + Desktop oficiais.
# (decisao do usuario: SEM as configuracoes pessoais do OpenCode —
#  nada de ~/.config/opencode vai para a imagem; so os binarios.)
#
# CLI: binario standalone oficial (tar.gz) -> /usr/local/bin/opencode
# Desktop: RPM oficial p/ Fedora x86_64 (opencode.ai/desktop lista
# .rpm/.deb/AppImage; no Fedora o canal natural e o .rpm, instalado
# via dnf no build). Diferente da Epic, aqui existe RPM oficial.
# URLs usam o endpoint /update/api/latest/... (sempre a versao atual).

set -uo pipefail

CLI_URL="https://opencode.ai/update/api/latest/cli/opencode/opencode-linux-x64.tar.gz"
DESKTOP_RPM_URL="https://opencode.ai/update/api/latest/desktop/opencode/opencode-desktop-linux-x86_64.rpm"

echo "=== fedorapi OpenCode (CLI + Desktop oficiais) ==="

TMP_DIR="$(mktemp -d)"

# --- CLI ---
if curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
     -o "$TMP_DIR/cli.tar.gz" "$CLI_URL"; then
  tar -xzf "$TMP_DIR/cli.tar.gz" -C "$TMP_DIR" 2>/dev/null || true
  BIN="$(find "$TMP_DIR" -maxdepth 2 -name opencode -type f | head -1 || true)"
  if [ -n "${BIN:-}" ] && [ -f "$BIN" ]; then
    install -m 755 "$BIN" /usr/local/bin/opencode
    echo "opencode CLI instalado: $(/usr/local/bin/opencode --version 2>/dev/null | head -1)"
  else
    echo "WARN: binario opencode nao encontrado no tarball da CLI" >&2
  fi
else
  echo "WARN: download da CLI do OpenCode falhou" >&2
fi

# --- Desktop (.rpm oficial) ---
if curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
     -o "$TMP_DIR/desktop.rpm" "$DESKTOP_RPM_URL"; then
  if dnf -y install "$TMP_DIR/desktop.rpm" >/dev/null 2>&1; then
    echo "opencode-desktop instalado (RPM): $(rpm -q --queryformat '%{VERSION}' opencode-desktop 2>/dev/null || echo '?')"
  else
    echo "WARN: dnf install do RPM do Desktop falhou (deps?) — ver log do build" >&2
  fi
else
  echo "WARN: download do Desktop (.rpm) falhou" >&2
fi

rm -rf "$TMP_DIR"
echo "OpenCode: somente pacotes (CLI + Desktop), sem configuracao pessoal"
