#!/usr/bin/env bash
# Customization script run during the image build
# Configures Plymouth, GDM, dconf, kernel cmdline and other customizations

set -euo pipefail

echo "=== fedorapi customization ==="

# --- Base preparation ---
# NOTE (2026-12-21): build binaries do NOT go to /usr/local — buildah
# discards /usr/local (and /var) when committing an ostree image, so
# anything written there vanished from the final image (bun/mise/usage
# etc. were missing on the installed system). Correct targets: /usr/bin
# (scripts 05/06/08/11/12/14/17) and /usr/share/fonts (16).
mkdir -p /usr/share/fonts

# --- Plymouth: fedorapi theme (two-step = replica of Fedora's spinner) ---
# The fedorapi theme (fedorapi.plymouth, two-step module) replicates the
# stock spinner from the user's machine: centered spinner (.5/.5), NO
# watermark (user decision 2026-12-21: spinner only, like the current
# machine — two-step only shows a watermark if watermark.png exists in
# ImageDir, and we deliberately do NOT copy one). The animation frames
# (animation-*/throbber-*) and lock-screen assets are copied from the
# installed stock spinner theme (plymouth-theme-spinner in packages.yml):
# assets match the image's plymouth version and the repo carries no PNGs
# (~370KB total).
FEDORAPI_PLYMOUTH_DIR=/usr/share/plymouth/themes/fedorapi
STOCK_SPINNER_DIR=/usr/share/plymouth/themes/spinner
if [ -d "$STOCK_SPINNER_DIR" ]; then
  mkdir -p "$FEDORAPI_PLYMOUTH_DIR"
  cp -a "$STOCK_SPINNER_DIR"/*.png "$FEDORAPI_PLYMOUTH_DIR/" 2>/dev/null || true
else
  echo "WARN: stock spinner theme missing — fedorapi Plymouth without animation" >&2
fi
# The Bluefin base ships watermark.png (Bluefin logo) INSIDE the stock
# spinner theme — remove it so the theme is a pure spinner, with no logo
# at all (same as the user's current machine).
rm -f "$FEDORAPI_PLYMOUTH_DIR/watermark.png"
if [ -d "$FEDORAPI_PLYMOUTH_DIR" ]; then
  echo "Setting fedorapi Plymouth theme..."
  plymouth-set-default-theme fedorapi || true
fi

# --- Kernel cmdline: parameters for Lenovo Ideapad 3 15ALC6 ---
# Create the kernel cmdline configuration file
mkdir -p /etc/kernel/cmdline.d
# Keep in sync with files/etc/kernel/cmdline.d/10-ideapad.conf
# (the files module already copies the file; this rewrite guarantees the
#  content even if module order changes). Current-machine params added
#  Dec 2026 at the user's request (see the files-module file for diffs).
cat > /etc/kernel/cmdline.d/10-ideapad.conf << 'EOF'
# Lenovo Ideapad 3 15ALC6 (Ryzen 5 5500U + Vega 7)
# Enable power profiles via DYTC v4
ideapad_laptop.allow_v4_dytc=Y
# Prevent freeze on suspend (disable MSFT touchpad wakeup)
msft0001:wakeup=disable
# Fortnite / EAC v2: required EVEN on AMD (official Epic/EAC guide).
# intel_iommu=on does not configure the AMD IOMMU — EAC only requires
# the flag present. Keep IOMMU (AMD-Vi) enabled in the BIOS.
intel_iommu=on
iommu.passthrough=0
lockdown=integrity
sysctl.kernel.kexec_load_disabled=1
# --- current-machine params (added Dec 2026 at the user's request) ---
suspend_latency_idle=1
split_lock_detect=off
iommu=force
amd_iommu=on
module.sig_enforce=1
lsm=lockdown,yama,integrity,selinux,bpf,landlock,ima
# Plymouth: without rhgb/splash dracut does NOT enable splash at boot
# (confirmed in the 2026-12-21 smoke test — installed system booted to text).
# loglevel=3: hides kernel/dracut warnings on normal boot (user request —
# silent boot; critical errors still appear).
quiet rhgb splash loglevel=3
EOF

echo "Kernel cmdline configured for Ideapad 3 15ALC6"

# --- dconf: GNOME settings ---
# Apply dconf overrides
if [ -d /etc/dconf/db/local.d ]; then
  echo "Applying dconf settings..."
  dconf update || true
fi

# --- GDM: interface scaling ---
# Configure 125% scale on the login screen (if needed)
# This would be done via dconf or a specific config file

# --- Default applications ---
# Papers as the default PDF viewer (evince was removed)
if [ -f /usr/share/applications/org.gnome.Papers.desktop ]; then
  echo "Setting Papers as the PDF default..."
  xdg-mime default org.gnome.Papers.desktop application/pdf 2>/dev/null || true
fi

# Ghostty as the default terminal (gnome-terminal was removed)
# Ensures the alternative and the system terminal-portal entry
if command -v ghostty >/dev/null 2>&1; then
  echo "Ghostty present as the default terminal"
  update-alternatives --set gnome-terminal /usr/bin/ghostty 2>/dev/null || true
fi

# Apps kept but HIDDEN from the menu (NoDisplay=true in the .desktop files
# in files/usr/share/applications/): gnome-system-monitor, btop, nano.
# They stay installed and usable via terminal/extensions.

echo "Customization done"
