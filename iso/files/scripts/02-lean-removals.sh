#!/usr/bin/env bash
# Removal of default packages/apps that must NOT ship in the fedorapi-lean ISO.
# Dev-only variant: removes games, virtualization, Steam/Epic, Sunshine,
# printing, Chrome PWAs, and other non-dev apps.
#
# Conditional: only removes what is installed. Removing a missing package
# with rpm-ostree breaks the build. List mirrored in iso/lists/removals.txt.

set -uo pipefail

echo "=== fedorapi-lean removals (conditional) ==="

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
  # Gaming / Steam / Epic (user decision: no games in lean)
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

# --- Prune full-edition desktop entries from the shared files payload ---
# The files module copies the complete usr/ and skel trees into both editions.
# Lean has only the Bluefin base, the shell and Firefox, so full-edition
# launchers would otherwise leak dead icons into the grid and create Games,
# Wine and other application folders for apps that are not installed.
FULL_DESKTOP_ENTRIES=(
  btop.desktop
  com.rustdesk.RustDesk.desktop
  com.steamgriddb.SGDBoop.desktop
  dev.lizardbyte.app.Sunshine.desktop
  epic_games_launcher.desktop
  gimp.desktop
  gnome-system-monitor-kde.desktop
  horizon-launcher.desktop
  horizon.desktop
  net.nokyan.Resources.Devel.desktop
  net.retrodeck.retrodeck.desktop
  org.gnome.Resources.desktop
  org.gnome.SystemMonitor.desktop
  org.gnome.Yelp.desktop
  org.mozilla.firefox.desktop
  org.prismlauncher.PrismLauncher.desktop
  yad-icon-browser.desktop
)
DESKTOP_DIR="/usr/share/applications"
for entry in "${FULL_DESKTOP_ENTRIES[@]}"; do
  rm -f -- "${DESKTOP_DIR}/${entry}"
done
rm -f -- "${DESKTOP_DIR}"/wine-*.desktop

# The Firefox Flatpak exports its own launcher. Remove the stale RPM copy
# from skel as well as the other full-edition user launchers.
SKEL_DESKTOP_DIR="/etc/skel/.local/share/applications"
SKEL_ONLY_DESKTOP_ENTRIES=(
  ai.opencode.desktop.desktop
  discord-424004941485572097.desktop
  net.nokyan.Resources.desktop
  org.gnome.Ptyxis.desktop
)
for entry in "${FULL_DESKTOP_ENTRIES[@]}" \
  "${SKEL_ONLY_DESKTOP_ENTRIES[@]}"; do
  rm -f -- "${SKEL_DESKTOP_DIR}/${entry}"
done
rm -f -- "${SKEL_DESKTOP_DIR}"/wine-*.desktop

# Chrome and its PWAs are installed later by the post-install preset.
if [ -d "$SKEL_DESKTOP_DIR" ]; then
  removed_pwas=0
  for f in "$SKEL_DESKTOP_DIR"/chrome-*.desktop; do
    [ -e "$f" ] || continue
    rm -f -- "$f"
    removed_pwas=$((removed_pwas + 1))
  done
  echo "Chrome PWA .desktop files removed: $removed_pwas"
fi

# None of these autostart targets exists in lean. The games-folder unit and
# skeleton directory are full-edition customizations too.
AUTOSTART_ENTRIES=(
  freellmapi-silent.desktop
  io.github.giantpinkrobots.varia.desktop
  it.mijorus.gearlever.desktop
  remmina-applet.desktop
  sunshine.desktop
)
for entry in "${AUTOSTART_ENTRIES[@]}"; do
  rm -f -- "/etc/skel/.config/autostart/${entry}"
done
rm -f -- /etc/skel/.config/systemd/user/fedorapi-games-folder.service
rm -f -- /etc/skel/.config/systemd/user/freellmapi-silent.service
rm -f -- /etc/skel/Games/.gitkeep
# rmdir is intentionally best-effort: the directory may already be absent.
rmdir /etc/skel/Games 2>/dev/null || true

# Firefox is the temporary default browser until the Chrome preset runs.
cat > /etc/skel/.config/mimeapps.list <<'EOF'
# Lean starts with Firefox; the post-install preset switches to Chrome.
[Default Applications]
x-scheme-handler/http=org.mozilla.firefox.desktop
x-scheme-handler/https=org.mozilla.firefox.desktop
EOF

# Override shared dconf defaults without changing the custom edition payload:
# no full-edition favorites, stale app positions or gaming/media folders.
cat > /etc/dconf/db/local.d/01-lean-overrides.db <<'EOF'
[org/gnome/shell]
app-picker-layout=@a{sa{sv}} []
favorite-apps=['org.mozilla.firefox.desktop', 'com.mitchellh.ghostty.desktop', 'org.gnome.Nautilus.desktop']

[org/gnome/desktop/app-folders]
folder-children=@as []
EOF
if ! dconf update; then
  echo "ERROR: failed to compile lean dconf overrides" >&2
  exit 1
fi

echo "Full-edition desktop entries and user defaults pruned"

# NOTE: COPR repos are intentionally KEPT in the final image (lean edition
# bakes the repos so presets and manual installs work without re-enabling).
# Do NOT delete their .repo files here.

echo "removals done: ${REMOVED} removed, ${SKIPPED} already absent"
