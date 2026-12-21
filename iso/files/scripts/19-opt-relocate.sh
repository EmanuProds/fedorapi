#!/usr/bin/env bash
# Realoca payloads de /opt para /usr/lib (21/12/2026): o commit ostree
# (buildah) descarta /opt junto com /usr/local e /var — Chrome RPM,
# FreeLLMAPI (RPM) e o AppImage do Epic perdiam o payload inteiro no
# sistema instalado (RPM constava como instalado, binário sumia).
# Rodar DEPOIS dos installs (final da lista de scripts da receita).

set -uo pipefail

echo "=== fedorapi realoca /opt -> /usr/lib ==="

# --- Google Chrome (RPM instala em /opt/google/chrome) ---
if [ -d /opt/google/chrome ]; then
  mkdir -p /usr/lib/google
  mv /opt/google/chrome /usr/lib/google/chrome
  ln -sf /usr/lib/google/chrome/google-chrome /usr/bin/google-chrome-stable
  ln -sf /usr/lib/google/chrome/google-chrome /etc/alternatives/google-chrome
  echo "google-chrome: /opt/google/chrome -> /usr/lib/google/chrome"
else
  echo "WARN: /opt/google/chrome ausente — Chrome RPM nao instalado?" >&2
fi

# --- FreeLLMAPI (RPM instala em /opt/FreeLLMAPI) ---
if [ -d /opt/FreeLLMAPI ]; then
  mv /opt/FreeLLMAPI /usr/lib/FreeLLMAPI
  ln -sf /usr/lib/FreeLLMAPI/freellmapi-desktop /usr/bin/freellmapi-desktop
  # .desktop do RPM pode apontar Exec= para /opt — reescreve p/ /usr/lib
  grep -rl "/opt/FreeLLMAPI" /usr/share/applications/ 2>/dev/null | \
    while read -r d; do
      sed -i 's|/opt/FreeLLMAPI/|/usr/lib/FreeLLMAPI/|g' "$d"
    done
  echo "freellmapi: /opt/FreeLLMAPI -> /usr/lib/FreeLLMAPI"
else
  echo "WARN: /opt/FreeLLMAPI ausente — RPM do FreeLLMAPI nao instalado?" >&2
fi

# --- Epic Games Launcher (AppImage embutido pelo 03-epic.sh em /opt) ---
if [ -f /opt/fedorapi/EpicGamesLauncher.AppImage ]; then
  mkdir -p /usr/lib/fedorapi
  mv /opt/fedorapi/EpicGamesLauncher.AppImage /usr/lib/fedorapi/
  # wrapper /usr/bin/epic-games-launcher embute o caminho /opt
  sed -i 's|/opt/fedorapi/|/usr/lib/fedorapi/|g' /usr/bin/epic-games-launcher
  echo "epic: AppImage -> /usr/lib/fedorapi (wrapper atualizado)"
else
  echo "WARN: AppImage do Epic ausente em /opt/fedorapi" >&2
fi

# Ícone do FreeLLMAPI: o desktop aponta Icon=freellmapi-desktop, mas o
# RPM não shipa ícone no tema — procura um PNG no payload realocado e
# instala no hicolor (o cache é atualizado pelo 18-rebrand... rodando
# DEPOIS deste script? não: ordem da receita tem 18 antes de 19, então
# regenera aqui também, barato e idempotente).
if [ -d /usr/lib/FreeLLMAPI ] \
   && [ ! -f /usr/share/icons/hicolor/512x512/apps/freellmapi-desktop.png ]; then
  ICON_SRC="$(find /usr/lib/FreeLLMAPI -name '*.png' 2>/dev/null | head -1)"
  if [ -n "${ICON_SRC:-}" ]; then
    mkdir -p /usr/share/icons/hicolor/512x512/apps
    cp "$ICON_SRC" /usr/share/icons/hicolor/512x512/apps/freellmapi-desktop.png
    gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
    echo "freellmapi: ícone instalado a partir de $ICON_SRC"
  else
    echo "WARN: nenhum ícone PNG solto no payload do FreeLLMAPI" >&2
  fi
fi
exit 0