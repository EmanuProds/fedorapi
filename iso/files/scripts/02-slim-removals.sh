#!/usr/bin/env bash
# Removal of default packages/apps that must NOT ship in the fedorapi-slim ISO.
# Dev-only variant: removes games, virtualization, Steam/Epic, Sunshine,
# printing, Chrome PWAs, and other non-dev apps.
#
# Conditional: only removes what is installed. Removing a missing package
# with rpm-ostree breaks the build. List mirrored in iso/lists/removals.txt.

set -uo pipefail

echo "=== fedorapi-slim removals (conditional) ==="

REMOVALS=(
  # --- Confirmed exclusions ---
  fedora-bookmarks
  fedora-chromium-config
  fedora-chromium-config-gnome
  firefox
  firefox-langpacks
  gnome-shell-extension-background-logo
  gnome-software
  gnome-software-rpm-ostree
  yelp
  # --- Replaced ---
  gnome-terminal
  ptyxis                         # default terminal is Ghostty (user request)
  htop
  vim
  # --- Alternative shells ---
  fish
  zsh
  # --- Removed GNOME apps ---
  gnome-maps
  gnome-calls
  gnome-contacts
  boxes
  rhythmbox
  cheese
  # --- PDF replaced by Papers ---
  evince
  evince-thumbnailer
  evince-previewer
  # --- Office suite ---
  libreoffice
  libreoffice-calc
  libreoffice-writer
  libreoffice-impress
  libreoffice-core
  libreoffice-langpack-pt_BR
  libreoffice-langpack-en
  # --- GNOME games (all) ---
  five-or-more
  four-in-a-row
  iagno
  aisleriot
  gnome-chess
  gnome-mahjongg
  gnome-mines
  gnome-sudoku
  gnome-tetravex
  gnome-klotski
  gnome-robots
  gnome-nibbles
  gnome-letters
  gnome-taquin
  gnome-turtle
  gnome-quadrapassel
  gnome-2048
  # --- Duplicate backup ---
  borgbackup
  # --- Slim-only removals (games, virtualization, streaming, printing) ---
  # Gaming / Steam / Epic (user decision: no games in slim)
  steam
  steam-devices
  fdk-aac-free
  gamescope
  mangohud
  umu-launcher
  vkBasalt
  vulkan-tools
  lsfg-vk
  inputplumber
  ryzenadj
  bees
  duperemove
  # Wine and Windows compatibility
  wine-core
  wine-desktop
  wine-mono
  winetricks
  # Virtualization (Docker is kept for dev use)
  virt-manager
  libvirt
  qemu-kvm
  # Gameplay streaming
  Sunshine
  # Printing
  cups-pdf
  # --- Asian fonts ---
  google-noto-sans-cjk-fonts
  google-noto-sans-balinese-fonts
  google-noto-sans-egyptian-hieroglyphs-fonts
  google-noto-sans-javanese-fonts
  google-noto-sans-sundanese-fonts
  google-noto-sans-cjk-vf-fonts
  google-noto-sans-mono-cjk-vf-fonts
  google-noto-serif-cjk-vf-fonts
  google-noto-sans-khmer-vf-fonts
  google-noto-serif-khmer-vf-fonts
  google-noto-sans-lao-vf-fonts
  google-noto-serif-lao-vf-fonts
  google-noto-sans-thai-vf-fonts
  google-noto-serif-thai-vf-fonts
  google-noto-sans-bengali-vf-fonts
  google-noto-serif-bengali-vf-fonts
  google-noto-sans-devanagari-vf-fonts
  google-noto-serif-devanagari-vf-fonts
  google-noto-sans-kannada-vf-fonts
  google-noto-serif-kannada-vf-fonts
  google-noto-sans-malayalam-vf-fonts
  google-noto-serif-malayalam-vf-fonts
  google-noto-sans-tamil-vf-fonts
  google-noto-serif-tamil-vf-fonts
  google-noto-sans-telugu-vf-fonts
  google-noto-serif-telugu-vf-fonts
  google-noto-sans-oriya-vf-fonts
  google-noto-serif-oriya-vf-fonts
  google-noto-sans-sinhala-vf-fonts
  google-noto-serif-sinhala-vf-fonts
  google-noto-sans-myanmar-vf-fonts
  google-noto-serif-myanmar-vf-fonts
  google-noto-sans-mongolian-vf-fonts
  google-noto-serif-mongolian-vf-fonts
  google-noto-sans-tibetan-vf-fonts
  google-noto-serif-tibetan-vf-fonts
  google-noto-sans-arabic-vf-fonts
  google-noto-naskh-arabic-vf-fonts
  google-noto-sans-hebrew-vf-fonts
  google-noto-serif-hebrew-vf-fonts
  google-noto-sans-armenian-vf-fonts
  google-noto-serif-armenian-vf-fonts
  google-noto-sans-georgian-vf-fonts
  google-noto-serif-georgian-vf-fonts
  # --- Asian input methods ---
  ibus-mozc
  mozc
  ibus-unikey
  ibus-anthy
  ibus-chewing
  ibus-hangul
  ibus-libpinyin
  # --- Asian langpacks ---
  langpacks-ja
  langpacks-ko
  langpacks-zh_CN
  langpacks-zh_TW
  langpacks-th
  langpacks-vi
)

REMOVED=0
SKIPPED=0
for pkg in "${REMOVALS[@]}"; do
  if rpm -q "$pkg" >/dev/null 2>&1; then
    echo "removing: $pkg"
    if dnf -y remove --noautoremove "$pkg" >/dev/null 2>&1; then
      REMOVED=$((REMOVED + 1))
    else
      echo "WARN: failed to remove $pkg (continuing)"
    fi
  else
    echo "absent (ok, already out of the base): $pkg"
    SKIPPED=$((SKIPPED + 1))
  fi
done

# --- Remove Chrome PWA .desktop files from skel (webapps removed in slim) ---
# Chrome RPM stays (default browser), but the PWA shortcut .desktop files
# are NOT part of the slim variant.
PWA_DIR="/etc/skel/.local/share/applications"
if [ -d "$PWA_DIR" ]; then
  removed_pwas=0
  for f in "$PWA_DIR"/chrome-*.desktop; do
    [ -e "$f" ] || continue
    rm -f "$f"
    removed_pwas=$((removed_pwas + 1))
  done
  echo "Chrome PWA .desktop files removed: $removed_pwas"
fi

# COPR repos used only to install packages at build time: their .repo files
# do not go into the final image.
rm -f /etc/yum.repos.d/*ghostty* /etc/yum.repos.d/*pgdev* /etc/yum.repos.d/*atim*starship* /etc/yum.repos.d/*shadowblip* /etc/yum.repos.d/*jackgreiner* /etc/yum.repos.d/*rivenirvana* 2>/dev/null || true

echo "removals done: ${REMOVED} removed, ${SKIPPED} already absent"
