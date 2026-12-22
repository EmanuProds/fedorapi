#!/usr/bin/env bash
# OpenCode packages in the ISO: official CLI + Desktop.
# (user decision: WITHOUT the personal OpenCode configuration —
#  nothing from ~/.config/opencode goes into the image; binaries only.)
#
# CLI: official standalone binary (tar.gz) -> /usr/bin/opencode
# Desktop: official Fedora x86_64 RPM (opencode.ai/desktop lists
# .rpm/.deb/AppImage; on Fedora the natural channel is the .rpm,
# installed via dnf at build time). Unlike Epic, an official RPM exists
# here. URLs use the /update/api/latest/... endpoint (always the
# current version).

set -uo pipefail

CLI_URL="https://opencode.ai/update/api/latest/cli/opencode/opencode-linux-x64.tar.gz"
DESKTOP_RPM_URL="https://opencode.ai/update/api/latest/desktop/opencode/opencode-desktop-linux-x86_64.rpm"

echo "=== fedorapi OpenCode (official CLI + Desktop) ==="

TMP_DIR="$(mktemp -d)"

# --- CLI ---
if curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
     -o "$TMP_DIR/cli.tar.gz" "$CLI_URL"; then
  tar -xzf "$TMP_DIR/cli.tar.gz" -C "$TMP_DIR" 2>/dev/null || true
  BIN="$(find "$TMP_DIR" -maxdepth 2 -name opencode -type f | head -1 || true)"
  if [ -n "${BIN:-}" ] && [ -f "$BIN" ]; then
    install -m 755 "$BIN" /usr/bin/opencode
    echo "opencode CLI installed: $(/usr/bin/opencode --version 2>/dev/null | head -1)"
  else
    echo "WARN: opencode binary not found in the CLI tarball" >&2
  fi
else
  echo "WARN: OpenCode CLI download failed" >&2
fi

# --- Desktop (official .rpm) ---
if curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
     -o "$TMP_DIR/desktop.rpm" "$DESKTOP_RPM_URL"; then
  if dnf -y install "$TMP_DIR/desktop.rpm" >/dev/null 2>&1; then
    echo "opencode-desktop installed (RPM): $(rpm -q --queryformat '%{VERSION}' opencode-desktop 2>/dev/null || echo '?')"
  else
    echo "WARN: dnf install of the Desktop RPM failed (deps?) — see build log" >&2
  fi
else
  echo "WARN: Desktop (.rpm) download failed" >&2
fi

rm -rf "$TMP_DIR"
echo "OpenCode: packages only (CLI + Desktop), no personal configuration"
