#!/usr/bin/env bash
# Relocate payloads from /opt to /usr/lib (2026-12-21): the ostree commit
# (buildah) discards /opt together with /usr/local and /var — the Chrome
# RPM, FreeLLMAPI (RPM) and the Epic AppImage lost their whole payload on
# the installed system (RPM showed as installed, binary vanished).
# Run AFTER the installs (end of the recipe script list).

set -uo pipefail

echo "=== fedorapi relocate /opt -> /usr/lib ==="

# --- Google Chrome (RPM installs to /opt/google/chrome) ---
if [ -d /opt/google/chrome ]; then
  mkdir -p /usr/lib/google
  mv /opt/google/chrome /usr/lib/google/chrome
  ln -sf /usr/lib/google/chrome/google-chrome /usr/bin/google-chrome-stable
  ln -sf /usr/lib/google/chrome/google-chrome /etc/alternatives/google-chrome
  echo "google-chrome: /opt/google/chrome -> /usr/lib/google/chrome"
else
  echo "WARN: /opt/google/chrome missing — Chrome RPM not installed?" >&2
fi

# --- FreeLLMAPI (RPM installs to /opt/FreeLLMAPI) ---
if [ -d /opt/FreeLLMAPI ]; then
  mv /opt/FreeLLMAPI /usr/lib/FreeLLMAPI
  ln -sf /usr/lib/FreeLLMAPI/freellmapi-desktop /usr/bin/freellmapi-desktop
  # the RPM's .desktop may point Exec= at /opt — rewrite to /usr/lib
  grep -rl "/opt/FreeLLMAPI" /usr/share/applications/ 2>/dev/null | \
    while read -r d; do
      sed -i 's|/opt/FreeLLMAPI/|/usr/lib/FreeLLMAPI/|g' "$d"
    done
  echo "freellmapi: /opt/FreeLLMAPI -> /usr/lib/FreeLLMAPI"
else
  echo "WARN: /opt/FreeLLMAPI missing — FreeLLMAPI RPM not installed?" >&2
fi

# --- Epic Games Launcher (AppImage embedded by 03-epic.sh in /opt) ---
if [ -f /opt/fedorapi/EpicGamesLauncher.AppImage ]; then
  mkdir -p /usr/lib/fedorapi
  mv /opt/fedorapi/EpicGamesLauncher.AppImage /usr/lib/fedorapi/
  # the /usr/bin/epic-games-launcher wrapper embeds the /opt path
  sed -i 's|/opt/fedorapi/|/usr/lib/fedorapi/|g' /usr/bin/epic-games-launcher
  echo "epic: AppImage -> /usr/lib/fedorapi (wrapper updated)"
else
  echo "WARN: Epic AppImage missing in /opt/fedorapi" >&2
fi

# FreeLLMAPI icon: the desktop points Icon=freellmapi-desktop, but the
# RPM ships no icon in the theme — look for a PNG in the relocated
# payload and install it into hicolor (the cache is refreshed by
# 18-rebrand... running AFTER this script? no: recipe order has 18
# before 19, so regenerate here too — cheap and idempotent).
if [ -d /usr/lib/FreeLLMAPI ] \
   && [ ! -f /usr/share/icons/hicolor/512x512/apps/freellmapi-desktop.png ]; then
  ICON_SRC="$(find /usr/lib/FreeLLMAPI -name '*.png' 2>/dev/null | head -1)"
  if [ -n "${ICON_SRC:-}" ]; then
    mkdir -p /usr/share/icons/hicolor/512x512/apps
    cp "$ICON_SRC" /usr/share/icons/hicolor/512x512/apps/freellmapi-desktop.png
    gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
    echo "freellmapi: icon installed from $ICON_SRC"
  elif [ -f /usr/lib/FreeLLMAPI/resources/app.asar ]; then
    # icon only inside app.asar (assets/appicon_1024.png in the current
    # build): extract the largest *icon*.png entry from the asar header.
    if python3 - <<'PYEOF'; then
import json, os, struct, sys
asar = "/usr/lib/FreeLLMAPI/resources/app.asar"
dest = "/usr/share/icons/hicolor/512x512/apps/freellmapi-desktop.png"
try:
    data = open(asar, "rb").read()
    hsize = struct.unpack("<I", data[4:8])[0]
    jlen = struct.unpack("<I", data[12:16])[0]
    hdr = json.loads(data[16:16+jlen])
    base = 8 + hsize
    hits = []
    def walk(node, prefix):
        for name, e in (node.get("files") or {}).items():
            path = f"{prefix}/{name}" if prefix else name
            if "files" in e:
                walk(e, path)
            elif "icon" in path.lower() and path.lower().endswith((".png", ".svg")):
                hits.append((e.get("size", 0), path, int(e.get("offset", 0))))
    walk(hdr, "")
    if not hits:
        sys.exit(1)
    hits.sort(reverse=True)
    size, path, off = hits[0]
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    open(dest, "wb").write(data[base+off:base+off+size])
    print(f"asar: {path} ({size} bytes)")
except Exception as e:
    print(f"asar extract failed: {e}", file=sys.stderr)
    sys.exit(1)
PYEOF
      gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
      echo "freellmapi: icon extracted from app.asar"
    else
      echo "WARN: FreeLLMAPI icon not found (neither loose nor in the asar)" >&2
    fi
  else
    echo "WARN: no loose PNG icon in the FreeLLMAPI payload" >&2
  fi
fi
exit 0
