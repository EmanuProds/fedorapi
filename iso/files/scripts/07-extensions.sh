#!/usr/bin/env bash
# User's GNOME extensions installed IN THE IMAGE (system-wide), from the
# UUIDs in the dotfiles (lists/extensions.txt of fedorapi — excluding the
# known 404s: gradia-integration and mosaicwm).
#
# GSConnect does NOT go here: the extensions.gnome.org version has
# hardcoded user paths; we use the system RPM
# (gnome-shell-extension-gsconnect in packages.yml).
# system-monitor@gnome-shell-extensions.gcampax.github.com usually ships
# in the base's gnome-shell-extensions package — if the directory
# already exists, skip the download.
#
# Method: extensions.gnome.org extension-info API by UUID +
# image shell_version -> download_url -> unzip into
# /usr/share/gnome-shell/extensions/<uuid> -> glib-compile-schemas.
#
# WARNING (bug fixed Dec 2026): the right endpoint is extension-info
# (FLAT response with download_url). extension-query (search) returns
# {"extensions": [...]} WITHOUT download_url at the top — the old parse
# (.get on the root dict) returned empty for EVERY uuid and the script
# silently skipped all 15 extensions ("no compatible version"), and the
# ISO shipped with only the 2 already in the base (caffeine,
# gradia-integration).

set -uo pipefail

EXTENSIONS=(
  adw-gtk3-colorizer@NiffirgkcaJ.github.com
  Bluetooth-Battery-Meter@maniacx.github.com
  caffeine@patapon.info
  center-window@mmc
  gtk3-auto-dark@swsnr.de
  hide-universal-access@akiirui.github.io
  hotedge@jonathan.jdoda.ca
  just-perfection-desktop@just-perfection
  legacyschemeautoswitcher@joshimukul29.gmail.com
  rounded-window-corners@fxgn
  shotzy@SamkitJain660.github.io
  system-monitor@gnome-shell-extensions.gcampax.github.com
  tasks-in-panel@fthx
  touchpad@gpawru
  dhruva@narkagni
  gradia-integration@alexandervanhee.github.io
  soft-brightness-plus@joelkitching.com
  # ChairLift Desktop Integrations toggle needs it installed (2026-12-24).
  tailscale-gnome-qs@tailscale-qs.github.io
  # tilingshell removed at the user's request (Dec 2026)
)

echo "=== fedorapi GNOME extensions (system-wide) ==="

SHELL_VER="$(gnome-shell --version 2>/dev/null | awk '{print $NF}' | cut -d. -f1,2)"
[ -n "${SHELL_VER:-}" ] || SHELL_VER="51"
echo "GNOME Shell in the image: $SHELL_VER"

OK=0
SKIP=0
FAIL=0
for uuid in "${EXTENSIONS[@]}"; do
  DEST="/usr/share/gnome-shell/extensions/$uuid"
  if [ -d "$DEST" ]; then
    echo "already in base (ok): $uuid"
    SKIP=$((SKIP + 1))
    continue
  fi
  API="https://extensions.gnome.org/extension-info/?uuid=${uuid}&shell_version=${SHELL_VER}"
  JSON="$(curl -fsS --retry 2 --connect-timeout 20 "$API" 2>/dev/null || true)"
  URL="$(printf '%s' "$JSON" | python3 -c 'import json,sys
try:
    print(json.load(sys.stdin).get("download_url",""))
except Exception:
    print("")' 2>/dev/null || true)"
  if [ -z "${URL:-}" ]; then
    echo "WARN: no compatible version on extensions.gnome.org: $uuid" >&2
    FAIL=$((FAIL + 1))
    continue
  fi
  TMP_ZIP="$(mktemp)"
  if curl -fsSL --retry 2 --connect-timeout 30 -o "$TMP_ZIP" "https://extensions.gnome.org${URL}" 2>/dev/null; then
    mkdir -p "$DEST"
    if python3 -m zipfile -e "$TMP_ZIP" "$DEST" 2>/dev/null; then
      echo "installed: $uuid"
      OK=$((OK + 1))
    else
      echo "WARN: unzip failed: $uuid" >&2
      FAIL=$((FAIL + 1))
    fi
  else
    echo "WARN: download failed: $uuid" >&2
    FAIL=$((FAIL + 1))
  fi
  rm -f "$TMP_ZIP"
done

# Schemas: global (default) + per-extension when a schemas/ dir exists
glib-compile-schemas /usr/share/glib-2.0/schemas 2>/dev/null || true
for d in /usr/share/gnome-shell/extensions/*/schemas; do
  [ -d "$d" ] && glib-compile-schemas "$d" 2>/dev/null || true
done

echo "extensions: ${OK} installed, ${SKIP} already in base, ${FAIL} failed (see warnings above)"
echo "NOTE: enablement/list comes from dconf (enabled-extensions in the dump)."
