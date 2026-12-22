#!/usr/bin/env bash
# Rebrand Bluefin -> FedoraPI (user request, 2026-12-21): the name
# "Bluefin" leaked everywhere (anaconda installer title, GRUB entry,
# GNOME About, fastfetch, mammoth wallpaper). Here we swap os-release
# (NAME/PRETTY_NAME feed anaconda/bootc/GNOME/fastfetch); ID=fedorapi
# with ID_LIKE=fedora keeps detection compatibility.
#
# fedorapi-slim variant: PRETTY_NAME="FedoraPI Slim 45".

set -uo pipefail

echo "=== fedorapi-slim rebrand (Bluefin -> FedoraPI Slim) ==="

cat > /usr/lib/os-release <<'EOF'
NAME="FedoraPI Slim"
PRETTY_NAME="FedoraPI Slim 45"
ID=fedorapi-slim
ID_LIKE="fedora"
VERSION_ID=45
VERSION="45"
PLATFORM_ID="platform:f45"
HOME_URL="https://github.com/EmanuProds/fedorapi"
BUG_REPORT_URL="https://github.com/EmanuProds/fedorapi/issues"
LOGO=fedorapi
EOF
echo "os-release: $(grep '^PRETTY_NAME=' /usr/lib/os-release)"

# Sanity: assets shipped by the files module
for f in /usr/share/backgrounds/fedorapi/fedorapi-light.webp \
         /usr/share/backgrounds/fedorapi/fedorapi-dark.webp \
         /usr/share/fedorapi/fastfetch-fedora.txt; do
  [ -f "$f" ] || echo "WARN: asset missing in the image: $f" >&2
done

# Custom OpenCode icon: remove the theme's raster PNGs so the shipped SVG wins
for sz in 16x16 24x24 32x32 48x48 64x64 128x128 256x256 512x512; do
  rm -f "/usr/share/icons/hicolor/$sz/apps/opencode.png"
done

# Absolute Icon= in both OpenCode .desktop files
for d in /usr/share/applications/opencode-desktop.desktop \
         /usr/share/applications/ai.opencode.desktop.desktop; do
  if [ -f "$d" ]; then
    sed -i 's|^Icon=opencode$|Icon=/usr/share/icons/hicolor/scalable/apps/opencode.svg|' "$d"
  fi
done

# Icon cache
gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true

# Chairlift (Bluefin's Control Center): swap icon to FedoraPI logo
if [ -f /usr/share/applications/io.projectbluefin.chairlift.desktop ]; then
  sed -i 's/^Icon=io\.projectbluefin\.chairlift$/Icon=fedorapi/' \
    /usr/share/applications/io.projectbluefin.chairlift.desktop
fi
if [ -f /usr/share/ublue-os/bluefin-logos/bluefin.png ] \
   && [ -f /usr/share/pixmaps/fedorapi.png ]; then
  cp /usr/share/pixmaps/fedorapi.png \
     /usr/share/ublue-os/bluefin-logos/bluefin.png
fi

# System logos: restore FedoraPI art in pixmap paths
for f in /usr/share/pixmaps/fedora-logo.png \
         /usr/share/pixmaps/fedora-logo-icon.png \
         /usr/share/pixmaps/system-logo-white.png; do
  if [ -f "$f" ] && [ -f /usr/share/pixmaps/fedorapi.png ]; then
    cp /usr/share/pixmaps/fedorapi.png "$f"
    echo "logo restored: $f"
  fi
done

# Terminal MOTD ("Welcome to Bluefin" banner)
if [ -f /usr/share/ublue-os/motd/template.md ]; then
  python3 - <<'PYEOF'
import io, re
p = "/usr/share/ublue-os/motd/template.md"
s = io.open(p, encoding="utf-8").read()
s2 = re.sub(r"^(#\s*)\S+(\s+Welcome to Bluefin)", r"\g<1>\uf30a\2", s, count=1, flags=re.M)
if s2 != s:
    io.open(p, "w", encoding="utf-8").write(s2)
PYEOF
  sed -i \
    -e 's/Welcome to Bluefin/Welcome to FedoraPI Slim/' \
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
    d["image-name"] = "fedorapi-slim"
    d["image-vendor"] = "emanuprods"
    d["image-ref"] = "ostree-image-signed:docker://ghcr.io/emanuprods/fedorapi-slim"
    json.dump(d, open(p, "w", encoding="utf-8"), indent=2)
except Exception as e:
    print(f"WARN: image-info.json: {e}")
PYEOF
fi

# Fastfetch: remove the ublue-fastfetch alias so the user's config wins
if [ -f /etc/profile.d/ublue-fastfetch.sh ]; then
  sed -i "/alias fastfetch=/d; /alias neofetch=/d; /alias neowofetch=/d" \
    /etc/profile.d/ublue-fastfetch.sh
fi
if [ -f /usr/share/fish/vendor_conf.d/ublue-fastfetch.fish ]; then
  printf '%s\n' '# disabled by FedoraPI Slim (uses the user config)' \
    > /usr/share/fish/vendor_conf.d/ublue-fastfetch.fish
fi
exit 0
