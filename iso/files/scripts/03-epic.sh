#!/usr/bin/env bash
# Epic Games Launcher in the fedorapi ISO.
#
# Research (Dec 2026): Epic does NOT publish an official .rpm. For
# Fedora 43+ the official, supported format is the AppImage (the .deb is
# Ubuntu/Debian only). A community RPM exists (DXVSI/egl-fedora) but is
# unofficial — we do not use it.
#
# Immutable-system problem: the launcher self-updates by writing its own
# file. Under /usr (read-only) the update would fail. Solution: the
# official AppImage ships embedded in /usr/lib/fedorapi (read-only
# reserve; /opt is discarded by the ostree commit) and the
# /usr/bin/epic-games-launcher wrapper copies it to ~/.appimages on
# first run and from then on executes the user copy (mutable,
# auto-update OK; ~/.appimages is the user's default AppImage folder).

set -uo pipefail

EPIC_URL="https://launcher-public-service-prod06.ol.epicgames.com/launcher/api/installer/download/EpicGamesLauncher-x86_64.AppImage"
EMBEDDED="/usr/lib/fedorapi/EpicGamesLauncher.AppImage"

echo "=== fedorapi Epic Games Launcher (official AppImage) ==="

# --- Wrapper (always created, even if the download fails) ---
mkdir -p /usr/bin
cat > /usr/bin/epic-games-launcher << 'WRAP'
#!/usr/bin/env bash
# fedorapi wrapper: runs the user copy in ~/.appimages
# (mutable, allows auto-update) provisioned from the copy
# embedded in /usr/lib/fedorapi on first run.
set -e
EMBEDDED="/usr/lib/fedorapi/EpicGamesLauncher.AppImage"
USER_APP="$HOME/.appimages/EpicGamesLauncher.AppImage"
if [ -f "$EMBEDDED" ] && [ ! -f "$USER_APP" ]; then
  mkdir -p "$(dirname "$USER_APP")"
  cp "$EMBEDDED" "$USER_APP"
  chmod +x "$USER_APP"
fi
if [ -x "$USER_APP" ]; then
  exec "$USER_APP" "$@"
elif [ -x "$EMBEDDED" ]; then
  exec "$EMBEDDED" "$@"
else
  echo "Epic Games Launcher: AppImage not found (login required?)." >&2
  echo "Download at: https://launcher.epicgames.com/ (Fedora = AppImage)" >&2
  exit 1
fi
WRAP
chmod +x /usr/bin/epic-games-launcher

# --- Download of the official AppImage to /usr/lib/fedorapi ---
mkdir -p /usr/lib/fedorapi
TMP_APP="$(mktemp)"
if curl -fL --retry 3 --retry-delay 5 --connect-timeout 30 \
     -o "$TMP_APP" "$EPIC_URL" && [ "$(stat -c%s "$TMP_APP")" -gt 50000000 ]; then
  install -m 755 "$TMP_APP" "$EMBEDDED"
  echo "Epic Games Launcher embedded: $EMBEDDED ($(du -h "$EMBEDDED" | cut -f1))"
  # Icon: extract via 7z (--appimage-extract needs FUSE, absent at
  # build time; the AppImage carries usr/share/icons/hicolor/256x256/apps/
  # EpicGamesLauncher.png in its squashfs). Without an icon the .desktop
  # falls back to the generic one — hence the visible WARN.
  EXTRACT_DIR="$(mktemp -d)"
  if command -v 7z >/dev/null 2>&1; then
    7z x -y "$EMBEDDED" -o"$EXTRACT_DIR" >/dev/null 2>&1 || true
  fi
  ICON_SRC="$(find "$EXTRACT_DIR" -name '*.png' -printf '%s %p\n' 2>/dev/null | sort -nr | head -1 | cut -d' ' -f2-)"
  if [ -n "${ICON_SRC:-}" ] && [ -f "$ICON_SRC" ]; then
    mkdir -p /usr/share/icons/hicolor/256x256/apps
    cp "$ICON_SRC" /usr/share/icons/hicolor/256x256/apps/epic-games-launcher.png
    echo "icon extracted from AppImage: $(basename "$ICON_SRC")"
  else
    echo "WARN: Epic icon not extracted (falls back to generic)" >&2
  fi
  rm -rf "$EXTRACT_DIR"
else
  echo "WARN: Epic Games Launcher download failed — ISO ships without it;" >&2
  echo "WARN: download manually at https://launcher.epicgames.com/ (AppImage)." >&2
fi
rm -f "$TMP_APP"

echo "Epic Games Launcher configured (wrapper: /usr/bin/epic-games-launcher)"
