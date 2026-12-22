#!/usr/bin/env bash
# FreeLLMAPI in the ISO: official RPM from the GitHub releases
# (tashfeenahmed/freellmapi) — do NOT use the AppImage.
# The .rpm asset (freellmapi-desktop-<version>.x86_64.rpm) changes
# version on every release (almost daily), so the URL is resolved at
# build time. PRIMARY SOURCE: /etc/fedorapi/releases.env, written by
# the workflow ("Resolve releases" step) with the AUTHENTICATED
# github.token — the unauthenticated GitHub API rate-limits (403) the
# runners' shared IP and used to break this script silently
# (2026-12-20 builds). The /releases/latest API is a fallback for local
# builds only.
# Note: the app knows how to self-update by downloading a new release;
# on the immutable system the daily ISO rebuild is what rules.

set -uo pipefail

REL_ENV="/etc/fedorapi/releases.env"
API_URL="https://api.github.com/repos/tashfeenahmed/freellmapi/releases/latest"

echo "=== fedorapi FreeLLMAPI (official RPM) ==="

TMP_DIR="$(mktemp -d)"

RPM_URL=""
if [ -f "$REL_ENV" ]; then
  RPM_URL="$(sed -n 's/^FREELLMAPI_RPM_URL=//p' "$REL_ENV" | head -1)"
fi
if [ -z "$RPM_URL" ]; then
  # fallback: unauthenticated API (local build outside the workflow; may rate-limit)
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
  echo "WARN: could not find the FreeLLMAPI .rpm (neither releases.env nor API)" >&2
elif curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
        -o "$TMP_DIR/freellmapi.rpm" "$RPM_URL" \
     && dnf -y install "$TMP_DIR/freellmapi.rpm" >/dev/null 2>&1; then
  echo "FreeLLMAPI installed (RPM): $(rpm -q --queryformat '%{VERSION}' freellmapi-desktop 2>/dev/null || rpm -qa --queryformat '%{NAME} %{VERSION}\n' | grep -i freellmapi | head -1 || echo '?')"
else
  echo "WARN: FreeLLMAPI RPM install failed — see build log" >&2
fi
rm -rf "$TMP_DIR"
echo "FreeLLMAPI configured via RPM (no AppImage)"
