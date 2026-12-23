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

# Chairlift (Bluefin's Control Center): swap the icon to the FedoraPI
# logo and drop "Bluefin" from Comment/Keywords (main recipe got this
# in 62c58a7; slim needs it too).
if [ -f /usr/share/applications/io.projectbluefin.chairlift.desktop ]; then
  sed -i 's/^Icon=io\.projectbluefin\.chairlift$/Icon=fedorapi/' \
    /usr/share/applications/io.projectbluefin.chairlift.desktop
  sed -i 's/Bluefin/FedoraPI Slim/g' \
    /usr/share/applications/io.projectbluefin.chairlift.desktop
fi
# Polkit vendor: the installed actions are part of the image (the
# runtime brew prefix under /home/linuxbrew is not — see 18-rebrand.sh).
for p in /usr/share/polkit-1/actions/io.projectbluefin.chairlift.*.policy; do
  [ -f "$p" ] || continue
  sed -i 's|<vendor>Project Bluefin</vendor>|<vendor>FedoraPI Slim</vendor>|' "$p"
done
# discourse/documentation/system-update also mention Bluefin
for d in /usr/share/applications/discourse.desktop \
         /usr/share/applications/documentation.desktop \
         /usr/share/applications/system-update.desktop; do
  if [ -f "$d" ]; then
    sed -i \
      -e 's/Bluefin/FedoraPI Slim/g' \
      -e 's|https://github.com/ublue-os/bluefin|https://github.com/EmanuProds/fedorapi|' \
      -e 's|https://docs.projectbluefin.io|https://github.com/EmanuProds/fedorapi|' \
      "$d"
  fi
done
if [ -f /usr/share/ublue-os/bluefin-logos/bluefin.png ] \
   && [ -f /usr/share/pixmaps/fedorapi.png ]; then
  cp /usr/share/pixmaps/fedorapi.png \
     /usr/share/ublue-os/bluefin-logos/bluefin.png
fi

# System logos: restore FedoraPI art in pixmap paths.
# fedora-logo-sprite.png is skipped on purpose: it is still the genuine
# Fedora infinity logo (overwriting it would destroy real Fedora art).
for f in /usr/share/pixmaps/fedora-logo.png \
         /usr/share/pixmaps/fedora-logo-icon.png \
         /usr/share/pixmaps/fedora-logo-small.png \
         /usr/share/pixmaps/system-logo-white.png; do
  if [ -f "$f" ] && [ -f /usr/share/pixmaps/fedorapi.png ]; then
    cp /usr/share/pixmaps/fedorapi.png "$f"
    echo "logo restored: $f"
  fi
done

# Terminal MOTD ("Welcome to Bluefin" banner + tips): the glyph swap
# never ran — re.sub rejected the RAW replacement string ("bad escape
# \u"; full story in 18-rebrand.sh). Plain codepoint replace instead:
# nf-md-dinosaur (U+F1362 v3 / U+F0362 v2) -> nf-linux-fedora (U+F30A).
if [ -f /usr/share/ublue-os/motd/template.md ]; then
  python3 - <<'PYEOF'
import io
p = "/usr/share/ublue-os/motd/template.md"
s = io.open(p, encoding="utf-8").read()
FEDORA = chr(0xF30A)  # nf-linux-fedora
for dino in (chr(0xF1362), chr(0xF0362)):  # nf-md-dinosaur, v3/v2
    s = s.replace(dino, FEDORA)
io.open(p, "w", encoding="utf-8").write(s)
PYEOF
fi
for f in /usr/share/ublue-os/motd/template.md \
         /usr/share/ublue-os/motd/tips/*.md; do
  [ -f "$f" ] || continue
  # "Bluefin" -> "FedoraPI Slim" covers the welcome line and the
  # "[Ask Bluefin]" label; `ujust bluefin-cli` stays (command name).
  sed -i \
    -e 's/Ask Bluefin/Ask FedoraPI/' \
    -e 's/ujust bluefin-cli/ujust fedorapi-cli/' \
    -e '/\[Documentation\](/d' \
    -e 's/Bluefin/FedoraPI Slim/g' \
    -e 's|https://issues.projectbluefin.io|https://github.com/EmanuProds/fedorapi/issues|' \
    -e 's|https://ask.projectbluefin.io|https://github.com/EmanuProds/fedorapi/discussions|' \
    -e 's|https://docs.projectbluefin.io|https://github.com/EmanuProds/fedorapi|' \
    -e 's|https://github.com/ublue-os/bluefin|https://github.com/EmanuProds/fedorapi|' \
    "$f"
done
if [ -f /usr/share/ublue-os/motd/template.md ]; then
  echo "motd first line: $(head -n 1 /usr/share/ublue-os/motd/template.md)"
fi

# MOTD image line: exact booted image (same block as 18-rebrand.sh;
# env.sh is shared by both variants).
MOTD_ENV=/usr/share/ublue-os/motd/env.sh
if [ -f "$MOTD_ENV" ] && ! grep -q 'fedorapi: exact booted image' "$MOTD_ENV"; then
  cat >> "$MOTD_ENV" <<'EOF'

# fedorapi: exact booted image (image-info.json is static: it said
# ":stable" even on a develop deployment). ostree= -> booted deployment
# symlink -> <deploy>.origin -> container-image-reference.
_boot_path="$(sed -n 's/.*ostree=\([^ ]*\).*/\1/p' /proc/cmdline 2>/dev/null)"
_deploy="$(readlink -f "$_boot_path" 2>/dev/null)"
_ref="$(sed -n 's/^container-image-reference=//p' "${_deploy}.origin" 2>/dev/null | head -n 1)"
if [ -n "$_ref" ]; then
  _ref="${_ref#*:}"
  _ref="${_ref#docker://}"
  MOTD_IMAGE_NAME="${_ref%:*}"
  MOTD_IMAGE_TAG="${_ref##*:}"
  export MOTD_IMAGE_NAME MOTD_IMAGE_TAG
fi
unset _boot_path _deploy _ref
EOF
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
