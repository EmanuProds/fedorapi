#!/usr/bin/env bash
# gtk-theme-sync na ISO: binário Go compilado em tempo de build a partir
# da fonte vendorizada em /usr/lib/fedorapi/gtk-theme-sync (cópia de
# EmanuProds/gtk-theme-sync — manter em sincronia ao atualizar lá).
#
# O daemon sincroniza accent/tema do GNOME com Zed (zedwaita.json),
# Ghostty (temas gtk-theme-sync-*), settings.ini GTK3/4, icon-theme
# (Adwaita-<accent> do auto-adwaita-colors, script 13) e copia dos temas
# GTK3 do sistema para ~/.local/share/themes (Flatpak).
#
# A unit de usuário fica em /usr/lib/systemd/user/gtk-theme-sync.service
# e é ativada para todo usuário novo via skel
# (~/.config/systemd/user/graphical-session.target.wants/).
#
# FAIL-SOFT: sem `go` no build ou compilação quebrada, a ISO segue sem o
# daemon (os temas continuam válidos, só não seguem o accent em runtime).

set -uo pipefail

SRC_DIR="/usr/lib/fedorapi/gtk-theme-sync"
DST="/usr/local/bin/gtk-theme-sync"

echo "=== fedorapi gtk-theme-sync (Go) ==="

if command -v go >/dev/null 2>&1 && [ -f "$SRC_DIR/main.go" ]; then
  TMP_BIN="$(mktemp)"
  export GOCACHE="$(mktemp -d)"
  export GOPROXY=off   # zero dependências externas: build offline
  if (cd "$SRC_DIR" && go build -o "$TMP_BIN" .); then
    # reporta sucesso só se o install realmente funcionou (não engana)
    if install -m 755 "$TMP_BIN" "$DST"; then
      echo "gtk-theme-sync instalado: $DST"
    else
      echo "WARN: install do gtk-theme-sync em $DST falhou — ISO segue sem ele" >&2
    fi
    rm -f "$TMP_BIN"
  else
    echo "WARN: go build do gtk-theme-sync falhou — ISO segue sem ele" >&2
    rm -f "$TMP_BIN"
  fi
else
  echo "WARN: go ou fonte vendorizada ausente — gtk-theme-sync pulado" >&2
fi
exit 0