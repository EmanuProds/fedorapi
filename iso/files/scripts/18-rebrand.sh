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

# Ícone customizado do OpenCode: remover os PNGs raster do tema p/ o
# SVG embarcado vencer em qualquer tamanho (a 48px o GTK prefere o PNG
# de tamanho exato ao escalável — o dash mostrava o ícone original do
# RPM e o grid o customizado; confirmado via Gtk.IconTheme.choose_icon).
for sz in 16x16 24x24 32x32 48x48 64x64 128x128 256x256 512x512; do
  rm -f "/usr/share/icons/hicolor/$sz/apps/opencode.png"
done

# Icon= absoluto nos dois .desktop do OpenCode (desktop RPM + CLI):
# garante o SVG customizado no dash, no menu e nas pastas independente
# da precedência por tamanho do GTK (mesmo workaround aplicado à mão
# na instalação atual, agora comportamento de fábrica da imagem).
for d in /usr/share/applications/opencode-desktop.desktop \
         /usr/share/applications/ai.opencode.desktop.desktop; do
  if [ -f "$d" ]; then
    sed -i 's|^Icon=opencode$|Icon=/usr/share/icons/hicolor/scalable/apps/opencode.svg|' "$d"
  fi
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

# Logos do sistema: a base substitui os fedora-logo*.png do pixmaps por
# arte Bluefin (welcome do live, About do GNOME e header do Chairlift
# leem daí) — restaura a arte Fedora shipada nesses paths também.
for f in /usr/share/pixmaps/fedora-logo.png \
         /usr/share/pixmaps/fedora-logo-icon.png \
         /usr/share/pixmaps/system-logo-white.png; do
  if [ -f "$f" ] && [ -f /usr/share/pixmaps/fedorapi.png ]; then
    cp /usr/share/pixmaps/fedorapi.png "$f"
    echo "logo restaurado: $f"
  fi
done

# MOTD do terminal (banner "Welcome to Bluefin" + imagem no topo):
# template.md tem o texto/link literais; a linha da imagem vem de
# image-info.json (image-ref/image-tag via env.sh do motd).
if [ -f /usr/share/ublue-os/motd/template.md ]; then
  # Glifo antes do Welcome: troca o dinossauro (U+F0362) pelo da logo
  # Fedora do Nerd Fonts (U+F30A).
  python3 - <<'PYEOF'
import io, re
p = "/usr/share/ublue-os/motd/template.md"
s = io.open(p, encoding="utf-8").read()
s2 = re.sub(r"^(#\s*)\S+(\s+Welcome to Bluefin)", r"\g<1>\uf30a\2", s, count=1, flags=re.M)
if s2 != s:
    io.open(p, "w", encoding="utf-8").write(s2)
PYEOF
  sed -i \
    -e 's/Welcome to Bluefin/Welcome to FedoraPI/' \
    -e 's|https://issues.projectbluefin.io|https://github.com/EmanuProds/fedorapi/issues|' \
    -e 's|https://ask.projectbluefin.io|https://github.com/EmanuProds/fedorapi/discussions|' \
    -e 's|https://docs.projectbluefin.io|https://github.com/EmanuProds/fedorapi|' \
    /usr/share/ublue-os/motd/template.md
fi
if [ -f /usr/share/ublue-os/image-info.json ]; then
  python3 - <<'PYEOF'
import json
p = "/usr/share/ublue-os/image-info.json"
try:
    d = json.load(open(p, encoding="utf-8"))
    d["image-name"] = "fedorapi"
    d["image-vendor"] = "emanuprods"
    d["image-ref"] = "ostree-image-signed:docker://ghcr.io/emanuprods/fedorapi"
    json.dump(d, open(p, "w", encoding="utf-8"), indent=2)
except Exception as e:
    print(f"WARN: image-info.json: {e}")
PYEOF
fi

# Fastfetch: a base força a config Bluefin via alias no profile.d
# (alias fastfetch='ublue-fastfetch') e vendor_conf no fish — remove o
# alias p/ valer a config do usuário (skel, com logo Fedora).
if [ -f /etc/profile.d/ublue-fastfetch.sh ]; then
  sed -i "/alias fastfetch=/d; /alias neofetch=/d; /alias neowofetch=/d" \
    /etc/profile.d/ublue-fastfetch.sh
fi
if [ -f /usr/share/fish/vendor_conf.d/ublue-fastfetch.fish ]; then
  printf '%s\n' '# desabilitado pelo FedoraPI (usa a config do usuário)' \
    > /usr/share/fish/vendor_conf.d/ublue-fastfetch.fish
fi
exit 0