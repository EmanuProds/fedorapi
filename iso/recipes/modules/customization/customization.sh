#!/usr/bin/env bash
# Custom BlueBuild module for specific customizations
# Runs during the image build

set -euo pipefail

echo "=== customization module ==="

# Plymouth: install theme if the files exist
if [ -d /usr/share/plymouth/themes/fedorapi ]; then
  echo "fedorapi Plymouth theme found"
  plymouth-set-default-theme fedorapi 2>/dev/null || true
fi

# Kernel cmdline: make sure the Ideapad file exists
mkdir -p /etc/kernel/cmdline.d
if [ ! -f /etc/kernel/cmdline.d/10-ideapad.conf ]; then
  cat > /etc/kernel/cmdline.d/10-ideapad.conf << 'EOF'
ideapad_laptop.allow_v4_dytc=Y
msft0001:wakeup=disable
intel_iommu=on
iommu.passthrough=0
lockdown=integrity
sysctl.kernel.kexec_load_disabled=1
EOF
  echo "Ideapad kernel cmdline created"
fi

# dconf: refresh the database
if [ -d /etc/dconf/db/local.d ]; then
  dconf update 2>/dev/null || true
  echo "dconf updated"
fi

echo "customization module done"
