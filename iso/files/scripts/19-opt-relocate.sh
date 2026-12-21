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
  elif [ -f /usr/lib/FreeLLMAPI/resources/app.asar ]; then
    # Ícone só dentro do app.asar (assets/appicon_1024.png no build
    # atual): extrai a maior entrada *icon*.png do header do asar.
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
    print(f"asar extract falhou: {e}", file=sys.stderr)
    sys.exit(1)
PYEOF
      gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
      echo "freellmapi: ícone extraído do app.asar"
    else
      echo "WARN: ícone do FreeLLMAPI não encontrado (solto nem no asar)" >&2
    fi
  else
    echo "WARN: nenhum ícone PNG solto no payload do FreeLLMAPI" >&2
  fi
fi
exit 0