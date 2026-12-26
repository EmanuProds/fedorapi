#!/usr/bin/env bash
# Rebrand Bluefin -> FedoraPI (user request, 2026-12-21): the name
# "Bluefin" leaked everywhere (anaconda installer title, GRUB entry,
# GNOME About, fastfetch, mammoth wallpaper). Here we swap os-release
# (NAME/PRETTY_NAME feed anaconda/bootc/GNOME/fastfetch); ID=fedorapi
# with ID_LIKE=fedora keeps detection compatibility. The Fedora
# wallpaper and fastfetch logo go through the files module (dconf
# picture-uri + skel .config/fastfetch) — see the files in
# usr/share/backgrounds/fedorapi and usr/share/fedorapi.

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
# Build version stamp: ChairLift prefers IMAGE_VERSION over VERSION_ID and
# renders it as the build version ("45-YYYYMMDDHHMM", build time UTC).
echo "IMAGE_VERSION=\"45-$(date -u +%Y%m%d%H%M)\"" >> /usr/lib/os-release
echo "os-release: $(grep '^PRETTY_NAME=' /usr/lib/os-release)"

# Sanity: assets shipped by the files module (failing here = image
# without the right wallpaper/logo; visible in the build log).
for f in /usr/share/backgrounds/fedorapi/fedorapi-light.webp \
         /usr/share/backgrounds/fedorapi/fedorapi-dark.webp \
         /usr/share/fedorapi/fastfetch-ublue.txt; do
  [ -f "$f" ] || echo "WARN: asset missing in the image: $f" >&2
done

# Custom OpenCode icon: remove the theme's raster PNGs so the shipped
# SVG wins at any size (at 48px GTK prefers the exact-size PNG over the
# scalable one — the dash showed the RPM's original icon while the grid
# showed the custom one; confirmed via Gtk.IconTheme.choose_icon).
for sz in 16x16 24x24 32x32 48x48 64x64 128x128 256x256 512x512; do
  rm -f "/usr/share/icons/hicolor/$sz/apps/opencode.png"
done

# Absolute Icon= in both OpenCode .desktop files (desktop RPM + CLI):
# guarantees the custom SVG in the dash, menu and folders regardless of
# GTK's size precedence (same workaround applied by hand on the current
# install, now factory behavior of the image).
for d in /usr/share/applications/opencode-desktop.desktop \
         /usr/share/applications/ai.opencode.desktop.desktop; do
  if [ -f "$d" ]; then
    sed -i 's|^Icon=opencode$|Icon=/usr/share/icons/hicolor/scalable/apps/opencode.svg|' "$d"
  fi
done
# opencode-desktop.desktop is a second "OpenCode" entry (same Exec as
# ai.opencode.desktop.desktop): removed on request - one entry only,
# on the current machine and in the build (2026-12-23).
rm -f /usr/share/applications/opencode-desktop.desktop

# Icon cache: files shipped by the files module (opencode.svg,
# fedorapi.png) must enter the cache so GTK/GNOME see the right icon
# without depending on a runtime scan.
gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true

# Chairlift (Bluefin's Control Center): menu icon and internal logo
# pointed at Bluefin assets — swap to the shipped FedoraPI logo.
# Also replace "Bluefin" in Comment/Keywords so the app does not say Bluefin.
if [ -f /usr/share/applications/io.projectbluefin.chairlift.desktop ]; then
  # ublue-docs: the icon the owner uses on his machine (a ublue branding
  # icon shipped in hicolor/scalable/places).
  sed -i 's/^Icon=io\.projectbluefin\.chairlift$/Icon=ublue-docs/' \
    /usr/share/applications/io.projectbluefin.chairlift.desktop
  sed -i 's/Bluefin/FedoraPI/g' \
    /usr/share/applications/io.projectbluefin.chairlift.desktop
fi
# Chairlift polkit dialogs brand themselves "Project Bluefin" — swap the
# vendor on the installed actions (part of the image). The app binary is
# a stripped Go ELF: internal strings ("Updating the Bluefin CLI", the
# About copyright) would need byte-patching and stay as-is; the runtime
# brew prefix under /home/linuxbrew is not part of the image either.
for p in /usr/share/polkit-1/actions/io.projectbluefin.chairlift.*.policy; do
  [ -f "$p" ] || continue
  sed -i 's|<vendor>Project Bluefin</vendor>|<vendor>FedoraPI</vendor>|' "$p"
done
# discourse.desktop, documentation.desktop and system-update.desktop
# also mention Bluefin (Comment in several locales + Exec URLs).
for d in /usr/share/applications/discourse.desktop \
         /usr/share/applications/documentation.desktop \
         /usr/share/applications/system-update.desktop; do
  if [ -f "$d" ]; then
    sed -i \
      -e 's/Bluefin/FedoraPI/g' \
      -e 's|https://github.com/ublue-os/bluefin|https://github.com/EmanuProds/fedorapi|' \
      -e 's|https://docs.projectbluefin.io|https://github.com/EmanuProds/fedorapi|' \
      "$d"
    # ublue apps stay HIDDEN: only the Control Center (Chairlift) shows
    # in the menu (owner rule, 2026-12-23).
    if grep -q '^NoDisplay=' "$d"; then
      sed -i 's/^NoDisplay=.*/NoDisplay=true/' "$d"
    else
      echo 'NoDisplay=true' >> "$d"
    fi
  fi
done
if [ -f /usr/share/ublue-os/bluefin-logos/bluefin.png ] \
   && [ -f /usr/share/pixmaps/fedorapi.png ]; then
  cp /usr/share/pixmaps/fedorapi.png \
     /usr/share/ublue-os/bluefin-logos/bluefin.png
fi

# System logos (rebranded 2026-12-24): pixmaps' fedora-*.png are now the
# FedoraPI lockup (Universal Blue mark + FedoraPI text as paths, flat
# blue on light / all white on dark), generated by
# scripts/generate-brand.py from the image's ublue-logo-symbolic.svg and
# shipped by the files module in iso/files/usr/share/pixmaps.
#
# Chairlift's Updates-page wordmark is embedded as an SVG resource in its
# Go binary (extracted from the ELF: 500x240 viewBox 132.291x63.499) —
# NOT replaceable from the image build; only the .desktop, polkit and
# pixmap surfaces are.

# Terminal MOTD ("Welcome to Bluefin" banner + image at the top):
# template.md holds the literal text/link; the image line comes from
# image-info.json (image-ref/image-tag via motd's env.sh). tips/*.md
# also say "Bluefin" — a random tip shows on every login.
#
# Glyph before "Welcome": removed entirely (owner request, 2026-12-24) -
# plain "# Welcome to FedoraPI". History: a RAW string replacement once
# made re.sub reject "\u" and the dinosaur glyph survived every build
# since 2026-12-21; it was then swapped for the Fedora glyph and now
# removed. Strip any of the known glyphs and collapse the double space.
if [ -f /usr/share/ublue-os/motd/template.md ]; then
  python3 - <<'PYEOF'
import io
p = "/usr/share/ublue-os/motd/template.md"
s = io.open(p, encoding="utf-8").read()
for glyph in (chr(0xF30A), chr(0xF1362), chr(0xF0362)):
    s = s.replace(glyph, '')
s = s.replace('#  Welcome', '# Welcome')
io.open(p, "w", encoding="utf-8").write(s)
PYEOF
fi
for f in /usr/share/ublue-os/motd/template.md \
         /usr/share/ublue-os/motd/tips/*.md; do
  [ -f "$f" ] || continue
  # "Bluefin" -> "FedoraPI" covers "Welcome to Bluefin" and the
  # "[Ask Bluefin]" link label. The cli row keeps the upstream default
  # `ujust bluefin-cli` (ublue-cli/fedorapi-cli aliases reverted on
  # owner request, 2026-12-24: stock naming everywhere).
  sed -i \
    -e 's/Ask Bluefin/Ask FedoraPI/' \
    -e '/\[Documentation\](/d' \
    -e 's/Bluefin/FedoraPI/g' \
    -e 's|https://issues.projectbluefin.io|https://github.com/EmanuProds/fedorapi/issues|' \
    -e 's|https://ask.projectbluefin.io|https://github.com/EmanuProds/fedorapi/discussions|' \
    -e 's|https://docs.projectbluefin.io|https://github.com/EmanuProds/fedorapi|' \
    -e 's|https://github.com/ublue-os/bluefin|https://github.com/EmanuProds/fedorapi|' \
    "$f"
done
if [ -f /usr/share/ublue-os/motd/template.md ]; then
  echo "motd first line: $(head -n 1 /usr/share/ublue-os/motd/template.md)"
fi

# Compile dconf databases (including the GDM one from gdm.d/01-fedorapi-gdm,
# which mirrors the session clock setting on the login screen).
command -v dconf >/dev/null 2>&1 && dconf update || true

# ChairLift (Control Center) configuration for THIS variant, at the
# administrator path (wins over the shipped /usr/share default; partial
# files overlay onto upstream built-in defaults). Architecture decided
# 2026-12-24: Game Mode, Agents and Livery hidden (dead/off-brand on
# FedoraPI), our own brew bundles, our help links. The lean edition
# also uses this script (18-rebrand.sh) for its identity.
mkdir -p /etc/chairlift
cat > /etc/chairlift/config.yml <<'EOF'
maintenance_page:
  maintenance_cleanup_group:
    enabled: true
    actions:
      - title: "Install Essential preset"
        script: "/usr/libexec/fedorapi-preset-essential"
        sudo: true
      - title: "Install Developer preset"
        script: "/usr/libexec/fedorapi-preset-developer"
        sudo: true
      - title: "Install Gaming preset"
        script: "/usr/libexec/fedorapi-preset-gaming"
        sudo: true
      - title: "Install Full preset"
        script: "/usr/libexec/fedorapi-preset-full"
        sudo: true
      - title: "Switch to Standard edition"
        script: "/usr/libexec/fedorapi-edition-standard"
        sudo: true
      - title: "Switch to Custom edition"
        script: "/usr/libexec/fedorapi-edition-custom"
        sudo: true
  maintenance_freespace_group:
    enabled: true
  reset_group:
    enabled: false
features_page:
  gaming_group:
    enabled: false
  dx_group:
    enabled: true
  printers_group:
    enabled: true
  compass_group:
    enabled: true
  desktop_integrations_group:
    enabled: true
  bluefin_cli_group:
    enabled: true
tweaks_page:
  tweaks_group:
    enabled: true
gaming_page:
  gaming_group:
    enabled: true
agents_page:
  agents_group:
    enabled: false
  troubleshooting_group:
    enabled: false
livery_page:
  account_group:
    enabled: false
  wallpapers_group:
    enabled: false
  livery_app_grid_group:
    enabled: false
  livery_foundation_group:
    enabled: false
  livery_dock_group:
    enabled: false
applications_page:
  brew_bundles_group:
    enabled: true
    bundles_paths:
      - /usr/share/fedorapi/homebrew
help_page:
  help_resources_group:
    enabled: true
    website: https://github.com/EmanuProds/fedorapi
    issues: https://github.com/EmanuProds/fedorapi/issues
    chat: https://github.com/EmanuProds/fedorapi/discussions
EOF

# MOTD image line: show the EXACT booted image. env.sh reads the static
# image-info.json (tag "stable" even on a develop build); the ostree=
# kernel arg points at the booted deployment, whose .origin carries the
# real container reference (e.g. :br-develop-latest-45). Pure file read;
# image-info.json stays as fallback.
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
    d["image-name"] = "fedorapi"
    d["image-vendor"] = "emanuprods"
    d["image-ref"] = "ostree-image-signed:docker://ghcr.io/emanuprods/fedorapi"
    json.dump(d, open(p, "w", encoding="utf-8"), indent=2)
except Exception as e:
    print(f"WARN: image-info.json: {e}")
PYEOF
fi

# Fastfetch: the base forces the Bluefin config via a profile.d alias
# (alias fastfetch='ublue-fastfetch') and a fish vendor_conf — remove
# the alias so the user's config wins (skel, with the Fedora logo).
if [ -f /etc/profile.d/ublue-fastfetch.sh ]; then
  sed -i "/alias fastfetch=/d; /alias neofetch=/d; /alias neowofetch=/d" \
    /etc/profile.d/ublue-fastfetch.sh
fi
if [ -f /usr/share/fish/vendor_conf.d/ublue-fastfetch.fish ]; then
  printf '%s\n' '# disabled by FedoraPI (uses the user config)' \
    > /usr/share/fish/vendor_conf.d/ublue-fastfetch.fish
fi
# Ensure preset helper scripts are executable (files module may not
# preserve the mode bit).
chmod 755 /usr/libexec/fedorapi-preset* /usr/libexec/fedorapi-edition* 2>/dev/null || true

exit 0
