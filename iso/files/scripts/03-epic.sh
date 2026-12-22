#!/usr/bin/env bash
# Epic Games Launcher na ISO fedorapi.
#
# Pesquisa (dez/2026): a Epic NÃO publica .rpm oficial. Para Fedora 43+
# o formato oficial e suportado é o AppImage (o .deb é só Ubuntu/Debian).
# Existe RPM comunitario (DXVSI/egl-fedora), mas nao-oficial — nao usamos.
#
# Problema do imutavel: o launcher se auto-atualiza gravando o proprio
# arquivo. Em /usr (somente leitura) a atualizacao falharia. Solucao:
# o AppImage oficial vai embutido em /usr/lib/fedorapi (reserva
# somente-leitura; /opt e descartado pelo commit ostree) e o wrapper
# /usr/bin/epic-games-launcher copia para ~/.appimages na 1a execucao
# e a partir daí executa a copia do usuario (mutavel, auto-update OK;
# ~/.appimages é o local padrão de AppImages do usuário).

set -uo pipefail

EPIC_URL="https://launcher-public-service-prod06.ol.epicgames.com/launcher/api/installer/download/EpicGamesLauncher-x86_64.AppImage"
EMBEDDED="/usr/lib/fedorapi/EpicGamesLauncher.AppImage"

echo "=== fedorapi Epic Games Launcher (AppImage oficial) ==="

# --- Wrapper (sempre criado, mesmo se o download falhar) ---
mkdir -p /usr/bin
cat > /usr/bin/epic-games-launcher << 'WRAP'
#!/usr/bin/env bash
# Wrapper fedorapi: executa a copia do usuario em ~/.appimages
# (mutavel, permite auto-update) provisionada a partir da copia
# embutida em /usr/lib/fedorapi na primeira execucao.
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
  echo "Epic Games Launcher: AppImage nao encontrado (login necessario?)." >&2
  echo "Baixe em: https://launcher.epicgames.com/ (Fedora = AppImage)" >&2
  exit 1
fi
WRAP
chmod +x /usr/bin/epic-games-launcher

# --- Download do AppImage oficial para /usr/lib/fedorapi ---
mkdir -p /usr/lib/fedorapi
TMP_APP="$(mktemp)"
if curl -fL --retry 3 --retry-delay 5 --connect-timeout 30 \
     -o "$TMP_APP" "$EPIC_URL" && [ "$(stat -c%s "$TMP_APP")" -gt 50000000 ]; then
  install -m 755 "$TMP_APP" "$EMBEDDED"
  echo "Epic Games Launcher embutido: $EMBEDDED ($(du -h "$EMBEDDED" | cut -f1))"
  # Icone: extrai via 7z (o --appimage-extract precisa de FUSE, ausente
  # no build; o AppImage traz usr/share/icons/hicolor/256x256/apps/
  # EpicGamesLauncher.png no squashfs). Sem icone, o .desktop fica com
  # o generico — por isso o WARN visivel.
  EXTRACT_DIR="$(mktemp -d)"
  if command -v 7z >/dev/null 2>&1; then
    7z x -y "$EMBEDDED" -o"$EXTRACT_DIR" >/dev/null 2>&1 || true
  fi
  ICON_SRC="$(find "$EXTRACT_DIR" -name '*.png' -printf '%s %p\n' 2>/dev/null | sort -nr | head -1 | cut -d' ' -f2-)"
  if [ -n "${ICON_SRC:-}" ] && [ -f "$ICON_SRC" ]; then
    mkdir -p /usr/share/icons/hicolor/256x256/apps
    cp "$ICON_SRC" /usr/share/icons/hicolor/256x256/apps/epic-games-launcher.png
    echo "icone extraido do AppImage: $(basename "$ICON_SRC")"
  else
    echo "WARN: icone do Epic nao extraido (fica generico)" >&2
  fi
  rm -rf "$EXTRACT_DIR"
else
  echo "WARN: download do Epic Games Launcher falhou — ISO sai sem ele;" >&2
  echo "WARN: baixe manualmente em https://launcher.epicgames.com/ (AppImage)." >&2
fi
rm -f "$TMP_APP"

echo "Epic Games Launcher configurado (wrapper: /usr/bin/epic-games-launcher)"