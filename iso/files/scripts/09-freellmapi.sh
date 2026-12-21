#!/usr/bin/env bash
# FreeLLMAPI na ISO: RPM oficial das releases do GitHub
# (tashfeenahmed/freellmapi) — NAO usar o AppImage.
# O asset .rpm (freellmapi-desktop-<versao>.x86_64.rpm) muda de
# versao a cada release (quase diaria), entao a URL e resolvida em
# tempo de build. FONTE PRIMÁRIA: /etc/fedorapi/releases.env, gravado
# pelo workflow (step "Resolver releases") com github.token AUTENTICADO
# — a API sem auth do GitHub rate-limita (403) o IP compartilhado dos
# runners e quebrava este script em silêncio (builds de 20/12/2026).
# A API /releases/latest vira fallback apenas p/ build local.
# Nota: o app sabe se atualizar baixando release nova; no sistema
# imutavel quem manda e o rebuild diario da ISO.

set -uo pipefail

REL_ENV="/etc/fedorapi/releases.env"
API_URL="https://api.github.com/repos/tashfeenahmed/freellmapi/releases/latest"

echo "=== fedorapi FreeLLMAPI (RPM oficial) ==="

TMP_DIR="$(mktemp -d)"

RPM_URL=""
if [ -f "$REL_ENV" ]; then
  RPM_URL="$(sed -n 's/^FREELLMAPI_RPM_URL=//p' "$REL_ENV" | head -1)"
fi
if [ -z "$RPM_URL" ]; then
  # fallback: API sem auth (build local fora do workflow; pode dar rate-limit)
  JSON="$(curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 "$API_URL" 2>/dev/null || true)"
  RPM_URL="$(printf '%s' "$JSON" | python3 -c 'import json,sys
try:
    rel = json.load(sys.stdin)
    for a in rel.get("assets", []):
        if a["name"].endswith(".x86_64.rpm"):
            print(a["browser_download_url"]); break
except Exception:
    pass' 2>/dev/null || true)"
fi

if [ -z "$RPM_URL" ]; then
  echo "WARN: nao achei o .rpm do FreeLLMAPI (releases.env nem API)" >&2
elif curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
        -o "$TMP_DIR/freellmapi.rpm" "$RPM_URL" \
     && dnf -y install "$TMP_DIR/freellmapi.rpm" >/dev/null 2>&1; then
  echo "FreeLLMAPI instalado (RPM): $(rpm -q --queryformat '%{VERSION}' freellmapi-desktop 2>/dev/null || rpm -qa --queryformat '%{NAME} %{VERSION}\n' | grep -i freellmapi | head -1 || echo '?')"
else
  echo "WARN: install do RPM do FreeLLMAPI falhou — ver log do build" >&2
fi
rm -rf "$TMP_DIR"
echo "FreeLLMAPI configurado via RPM (sem AppImage)"