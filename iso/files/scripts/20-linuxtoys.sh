#!/usr/bin/env bash
# LinuxToys (psygreg/linuxtoys) in the ISO: official x86_64 RPM from the
# GitHub releases (the user's toolbox; lands in the grid's Tools folder
# via dconf app-folders). The asset URL changes every release, resolved
# at build time. PRIMARY SOURCE: /etc/fedorapi/releases.env (workflow,
# authenticated token — the unauthenticated API rate-limits); API
# fallback for local builds only. FAIL-SOFT: without it, the ISO ships
# without the tool.

set -uo pipefail

REL_ENV="/etc/fedorapi/releases.env"
API_URL="https://api.github.com/repos/psygreg/linuxtoys/releases/latest"

echo "=== fedorapi LinuxToys (official RPM) ==="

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
  echo "WARN: could not find the LinuxToys .rpm (neither releases.env nor API)" >&2
elif curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
        -o "$TMP_DIR/linuxtoys.rpm" "$RPM_URL" \
     && dnf -y install "$TMP_DIR/linuxtoys.rpm" >/dev/null 2>&1; then
  echo "LinuxToys installed: $(rpm -q --queryformat '%{VERSION}' linuxtoys 2>/dev/null || echo '?')"
else
  echo "WARN: LinuxToys RPM install failed — see build log" >&2
fi
rm -rf "$TMP_DIR"
exit 0
