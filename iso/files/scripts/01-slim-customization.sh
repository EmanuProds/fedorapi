#!/usr/bin/env bash
# Slim customization script run during the image build (fedorapi-slim)
# Configures Plymouth, GDM, dconf, kernel cmdline and other customizations
# for the dev-only variant.

set -euo pipefail

echo "=== fedorapi-slim customization ==="

# --- Base preparation ---
# NOTE: build binaries do NOT go to /usr/local — buildah discards /usr/local
# (and /var) when committing an ostree image. Correct targets: /usr/bin,
# /usr/share/fonts, etc.
mkdir -p /usr/share/fonts

# --- Plymouth: fedorapi-slim theme (stock spinner replica, no watermark) ---
FEDORAPI_PLYMOUTH_DIR=/usr/share/plymouth/themes/fedorapi
STOCK_SPINNER_DIR=/usr/share/plymouth/themes/spinner
if [ -d "$STOCK_SPINNER_DIR" ]; then
  mkdir -p "$FEDORAPI_PLYMOUTH_DIR"
  cp -a "$STOCK_SPINNER_DIR"/*.png "$FEDORAPI_PLYMOUTH_DIR/" 2>/dev/null || true
else
  echo "WARN: stock spinner theme missing — Plymouth without animation" >&2
fi
# Remove any watermark logo so the theme is a pure spinner
rm -f "$FEDORAPI_PLYMOUTH_DIR/watermark.png"
if [ -d "$FEDORAPI_PLYMOUTH_DIR" ]; then
  echo "Setting fedorapi-slim Plymouth theme..."
  plymouth-set-default-theme fedorapi || true
fi

# --- Kernel cmdline: stock Fedora params for Lenovo Ideapad 3 15ALC6 ---
# fedorapi-slim uses the STOCK Fedora kernel (not OGC). No OGC-specific
# flags (module.sig_enforce, intel_iommu for EAC, etc.). Secure Boot /
# MOK enrolment is handled by the installer/firstboot (unchanged).
mkdir -p /etc/kernel/cmdline.d
cat > /etc/kernel/cmdline.d/10-ideapad.conf << 'EOF'
# Lenovo Ideapad 3 15ALC6 (Ryzen 5 5500U + Vega 7)
# Enable power profiles via DYTC v4
ideapad_laptop.allow_v4_dytc=Y
# Prevent freeze on suspend (disable MSFT touchpad wakeup)
msft0001:wakeup=disable
# Silent boot: hide kernel/dracut text on normal boots
quiet rhgb splash loglevel=3
EOF

echo "Kernel cmdline configured for Ideapad 3 15ALC6"

# --- dconf: GNOME settings ---
if [ -d /etc/dconf/db/local.d ]; then
  echo "Applying dconf settings..."
  dconf update || true
fi

# --- Default applications ---
# Papers as the default PDF viewer (evince was removed)
if [ -f /usr/share/applications/org.gnome.Papers.desktop ]; then
  echo "Setting Papers as the PDF default..."
  xdg-mime default org.gnome.Papers.desktop application/pdf 2>/dev/null || true
fi

# Ghostty as the default terminal (gnome-terminal was removed)
if command -v ghostty >/dev/null 2>&1; then
  echo "Ghostty present as the default terminal"
  update-alternatives --set gnome-terminal /usr/bin/ghostty 2>/dev/null || true
fi

# Apps kept but HIDDEN from the menu (NoDisplay=true in .desktop files
# in files/usr/share/applications/): gnome-system-monitor, btop, nano.

echo "Customization done"
