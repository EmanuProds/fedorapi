#!/usr/bin/env bash
# Bun in the ISO: Fedora 45 has no 'bun' package in the default repos
# (verified with dnf list). We download the official binary from GitHub
# (oven-sh/bun) at build time and install it to /usr/bin.
# The ~/.bun/bin PATH/compat setup lives in
# files/etc/profile.d/10-fedorapi-dev.sh.
# Bun updates come via weekly ISO rebuilds (`bun upgrade` would try to
# write to /usr, an immutable system).

set -uo pipefail

BUN_URL="https://github.com/oven-sh/bun/releases/latest/download/bun-linux-x64.zip"

echo "=== fedorapi Bun (official binary) ==="

TMP_DIR="$(mktemp -d)"
if curl -fL --retry 3 --retry-delay 5 --connect-timeout 30 \
     -o "$TMP_DIR/bun.zip" "$BUN_URL"; then
  python3 -m zipfile -e "$TMP_DIR/bun.zip" "$TMP_DIR/extracted"
  SRC="$(find "$TMP_DIR/extracted" -name bun -type f | head -1 || true)"
  if [ -n "${SRC:-}" ] && [ -f "$SRC" ]; then
    install -m 755 "$SRC" /usr/bin/bun
    echo "bun installed: $(/usr/bin/bun --version 2>/dev/null || echo '?')"
    if [ -x /usr/libexec/fedorapi-bun-shims ]; then
      /usr/libexec/fedorapi-bun-shims /usr/bin || echo "WARN: bun shims failed"
    else
      echo "WARN: /usr/libexec/fedorapi-bun-shims missing; node/npm/npx shims skipped" >&2
    fi
  else
    echo "WARN: bun binary not found in the downloaded zip" >&2
  fi
else
  echo "WARN: Bun download failed — ISO ships without it;" >&2
  echo "WARN: install later with: curl -fsSL https://bun.sh/install | bash" >&2
fi
rm -rf "$TMP_DIR"
