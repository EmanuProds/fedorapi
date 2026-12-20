#!/usr/bin/env bash
# FreeLLMAPI na ISO: RPM oficial das releases do GitHub
# (tashfeenahmed/freellmapi) — NAO usar o AppImage.
# O asset .rpm (freellmapi-desktop-<versao>.x86_64.rpm) muda de
# versao a cada release (quase diaria), entao resolvemos a URL
# pela API /releases/latest em tempo de build.
# Nota: o app sabe se atualizar baixando release nova; no sistema
# imutavel quem manda e o rebuild semanal da ISO.

set -uo pipefail

API_URL="https://api.github.com/repos/tashfeenahmed/freellmapi/releases/latest"

echo "=== fedorapi FreeLLMAPI (RPM oficial) ==="

TMP_DIR="$(mktemp -d)"
JSON="$(curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 "$API_URL" 2>/dev/null || true)"
RPM_URL="$(printf '%s' "$JSON" | python3 -c 'import json,sys
try:
    rel = json.load(sys.stdin)
    for a in rel.get("assets", []):
        if a["name"].endswith(".x86_64.rpm"):
            print(a["browser_download_url"]); break
except Exception:
    pass' 2>/dev/null || true)"

if [ -z "${RPM_URL:-}" ]; then
  echo "WARN: nao achei o .rpm na ultima release do FreeLLMAPI" >&2
elif curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
        -o "$TMP_DIR/freellmapi.rpm" "$RPM_URL" \
     && dnf -y install "$TMP_DIR/freellmapi.rpm" >/dev/null 2>&1; then
  echo "FreeLLMAPI instalado (RPM): $(rpm -q --queryformat '%{VERSION}' freellmapi-desktop 2>/dev/null || rpm -qa --queryformat '%{NAME} %{VERSION}\n' | grep -i freellmapi | head -1 || echo '?')"
else
  echo "WARN: install do RPM do FreeLLMAPI falhou — ver log do build" >&2
fi
rm -rf "$TMP_DIR"
echo "FreeLLMAPI configurado via RPM (sem AppImage)"
