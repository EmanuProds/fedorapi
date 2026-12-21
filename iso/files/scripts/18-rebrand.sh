#!/usr/bin/env bash
# Rebrand Bluefin -> FedoraPI (pedido do usuário, 21/12/2026): o nome
# "Bluefin" vazava em todo lugar (título do instalador anaconda, entrada
# do GRUB, GNOME About, fastfetch, wallpaper de mamutes). Aqui trocamos
# o os-release (NAME/PRETTY_NAME alimentam anaconda/bootc/GNOME/
# fastfetch); ID=fedorapi com ID_LIKE=fedora mantém compatibilidade de
# detecção. Wallpaper Fedora e logo do fastfetch vão pelo módulo files
# (dconf picture-uri + skel .config/fastfetch) — ver arquivos em
# usr/share/backgrounds/fedorapi e usr/share/fedorapi.

set -uo pipefail

echo "=== fedorapi rebrand (Bluefin -> FedoraPI) ==="

cat > /usr/lib/os-release <<'EOF'
NAME="FedoraPI"
PRETTY_NAME="FedoraPI 45"
ID=fedorapi
ID_LIKE="fedora"
VERSION_ID=45
VERSION="45"
PLATFORM_ID="platform:f45"
HOME_URL="https://github.com/EmanuProds/fedorapi"
BUG_REPORT_URL="https://github.com/EmanuProds/fedorapi/issues"
LOGO=fedorapi
EOF
echo "os-release: $(grep '^PRETTY_NAME=' /usr/lib/os-release)"

# Sanidade: assets embarcados pelo módulo files (falha aqui = imagem
# sem wallpaper/logo corretos; log visível no build).
for f in /usr/share/backgrounds/fedorapi/fedorapi-light.webp \
         /usr/share/backgrounds/fedorapi/fedorapi-dark.webp \
         /usr/share/fedorapi/fastfetch-fedora.txt; do
  [ -f "$f" ] || echo "WARN: asset ausente na imagem: $f" >&2
done

# Cache de ícones: os arquivos shipados pelo módulo files (opencode.svg,
# fedorapi.png) precisam entrar no cache p/ o GTK/GNOME enxergarem o
# ícone certo sem depender de scan em runtime.
gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true

# Chairlift (Control Center da Bluefin): ícone do menu e logo interno
# apontavam p/ assets Bluefin — troca pelo logo FedoraPI shipado.
if [ -f /usr/share/applications/io.projectbluefin.chairlift.desktop ]; then
  sed -i 's/^Icon=io\.projectbluefin\.chairlift$/Icon=fedorapi/' \
    /usr/share/applications/io.projectbluefin.chairlift.desktop
fi
if [ -f /usr/share/ublue-os/bluefin-logos/bluefin.png ] \
   && [ -f /usr/share/pixmaps/fedorapi.png ]; then
  cp /usr/share/pixmaps/fedorapi.png \
     /usr/share/ublue-os/bluefin-logos/bluefin.png
fi
exit 0