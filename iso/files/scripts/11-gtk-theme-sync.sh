#!/usr/bin/env bash
# gtk-theme-sync in the ISO: Go binary compiled at build time from the
# vendored source in /usr/lib/fedorapi/gtk-theme-sync (copy of
# EmanuProds/gtk-theme-sync — keep in sync when updating there).
#
# The daemon syncs the GNOME accent/theme with Zed (zedwaita.json),
# Ghostty (gtk-theme-sync-* themes), GTK3/4 settings.ini, the icon theme
# (Adwaita-<accent> from auto-adwaita-colors, script 13) and copies the
# system GTK3 themes to ~/.local/share/themes (Flatpak).
#
# The user unit lives in /usr/lib/systemd/user/gtk-theme-sync.service
# and is enabled for every new user via skel
# (~/.config/systemd/user/graphical-session.target.wants/).
#
# FAIL-SOFT: without `go` at build time or a broken compile, the ISO
# ships without the daemon (themes stay valid, they just do not follow
# the accent at runtime).

set -uo pipefail

SRC_DIR="/usr/lib/fedorapi/gtk-theme-sync"
DST="/usr/bin/gtk-theme-sync"

echo "=== fedorapi gtk-theme-sync (Go) ==="

if command -v go >/dev/null 2>&1 && [ -f "$SRC_DIR/main.go" ]; then
  TMP_BIN="$(mktemp)"
  export GOCACHE="$(mktemp -d)"
  export GOPROXY=off   # zero external dependencies: offline build
  if (cd "$SRC_DIR" && go build -o "$TMP_BIN" .); then
    # report success only if the install really worked (no fooling around)
    if install -m 755 "$TMP_BIN" "$DST"; then
      echo "gtk-theme-sync installed: $DST"
    else
      echo "WARN: gtk-theme-sync install to $DST failed — ISO ships without it" >&2
    fi
    rm -f "$TMP_BIN"
  else
    echo "WARN: gtk-theme-sync go build failed — ISO ships without it" >&2
    rm -f "$TMP_BIN"
  fi
else
  echo "WARN: go or vendored source missing — gtk-theme-sync skipped" >&2
fi
exit 0
