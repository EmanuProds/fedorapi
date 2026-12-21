#!/usr/bin/env bash
# Extensoes GNOME do usuario instaladas NA IMAGEM (sistema), a partir
# dos UUIDs dos dotfiles (lists/extensions.txt do fedorapi — excluidos
# os 404 conhecidos: gradia-integration e mosaicwm).
#
# GSConnect NAO entra aqui: a versao do extensions.gnome.org tem
# caminhos hardcoded de usuario; usamos o RPM do sistema
# (gnome-shell-extension-gsconnect no packages.yml).
# system-monitor@gnome-shell-extensions.gcampax.github.com costuma
# ja vir no pacote gnome-shell-extensions da base — se o diretorio
# ja existir, pulamos o download.
#
# Metodo: API extension-info do extensions.gnome.org por UUID +
# shell_version da imagem -> download_url -> unzip em
# /usr/share/gnome-shell/extensions/<uuid> -> glib-compile-schemas.
#
# ATENÇÃO (bug corrigido dez/2026): o endpoint certo é extension-info
# (resposta FLAT com download_url). O extension-query (busca) devolve
# {"extensions": [...]} SEM download_url no topo — o parse antigo (.get
# no dict raiz) retornava vazio pra TODA uuid e o script pulava as 15
# extensões em silêncio ("sem versao compativel"), e a ISO saía só com
# as 2 que já vêm na base (caffeine, gradia-integration).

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
  # tilingshell removido a pedido do usuário (dez/2026)
)

echo "=== fedorapi GNOME extensions (sistema) ==="

SHELL_VER="$(gnome-shell --version 2>/dev/null | awk '{print $NF}' | cut -d. -f1,2)"
[ -n "${SHELL_VER:-}" ] || SHELL_VER="51"
echo "GNOME Shell na imagem: $SHELL_VER"

OK=0
SKIP=0
FAIL=0
for uuid in "${EXTENSIONS[@]}"; do
  DEST="/usr/share/gnome-shell/extensions/$uuid"
  if [ -d "$DEST" ]; then
    echo "ja na base (ok): $uuid"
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
    echo "WARN: sem versao compativel em extensions.gnome.org: $uuid" >&2
    FAIL=$((FAIL + 1))
    continue
  fi
  TMP_ZIP="$(mktemp)"
  if curl -fsSL --retry 2 --connect-timeout 30 -o "$TMP_ZIP" "https://extensions.gnome.org${URL}" 2>/dev/null; then
    mkdir -p "$DEST"
    if python3 -m zipfile -e "$TMP_ZIP" "$DEST" 2>/dev/null; then
      echo "instalada: $uuid"
      OK=$((OK + 1))
    else
      echo "WARN: unzip falhou: $uuid" >&2
      FAIL=$((FAIL + 1))
    fi
  else
    echo "WARN: download falhou: $uuid" >&2
    FAIL=$((FAIL + 1))
  fi
  rm -f "$TMP_ZIP"
done

# Schemas: global (padrao) + por-extensao quando existir schemas/
glib-compile-schemas /usr/share/glib-2.0/schemas 2>/dev/null || true
for d in /usr/share/gnome-shell/extensions/*/schemas; do
  [ -d "$d" ] && glib-compile-schemas "$d" 2>/dev/null || true
done

echo "extensions: ${OK} instaladas, ${SKIP} ja na base, ${FAIL} falhas (ver avisos acima)"
echo "NOTA: habilitacao/lista vem do dconf (enabled-extensions no dump)."
