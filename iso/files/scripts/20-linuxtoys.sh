#!/usr/bin/env bash
# LinuxToys (psygreg/linuxtoys) na ISO: RPM oficial x86_64 das releases
# do GitHub (caixa de ferramentas do usuário; fica na pasta Ferramentas
# do grid via dconf app-folders). A URL do asset muda a cada release,
# resolvida em tempo de build. FONTE PRIMÁRIA: /etc/fedorapi/releases.env
# (workflow, token autenticado — API sem auth rate-limita); fallback API
# apenas p/ build local. FAIL-SOFT: sem ele, a ISO segue sem a ferramenta.

set -uo pipefail

REL_ENV="/etc/fedorapi/releases.env"
API_URL="https://api.github.com/repos/psygreg/linuxtoys/releases/latest"

echo "=== fedorapi LinuxToys (RPM oficial) ==="

TMP_DIR="$(mktemp -d)"

RPM_URL=""
if [ -f "$REL_ENV" ]; then
  RPM_URL="$(sed -n 's/^LINUXTOYS_RPM_URL=//p' "$REL_ENV" | head -1)"
fi
if [ -z "$RPM_URL" ]; then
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
  echo "WARN: nao achei o .rpm do LinuxToys (releases.env nem API)" >&2
elif curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
        -o "$TMP_DIR/linuxtoys.rpm" "$RPM_URL" \
     && dnf -y install "$TMP_DIR/linuxtoys.rpm" >/dev/null 2>&1; then
  echo "LinuxToys instalado: $(rpm -q --queryformat '%{VERSION}' linuxtoys 2>/dev/null || echo '?')"
else
  echo "WARN: install do RPM do LinuxToys falhou — ver log do build" >&2
fi
rm -rf "$TMP_DIR"
exit 0