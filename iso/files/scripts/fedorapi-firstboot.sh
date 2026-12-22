#!/usr/bin/env bash
# Script run on first boot after installation
# Settings that cannot be done during the build

set -euo pipefail

echo "=== fedorapi first boot ==="

# --- Apply kernel cmdline ---
# Regenerate the initramfs with the new settings
dracut --regenerate-all --force || true

# --- Apply dconf ---
dconf update || true

# --- Secure Boot: stage the Universal Blue key enrollment (MOK) ---
# The ISO installer already tries the automatic staging, and on a
# Ventoy boot that step may not have happened. Here the request is
# prepared for the MokManager blue screen on the next reboot — valid
# for the OGC kernel AND the kmods (xone/ryzen_smu), all signed with
# the same key. Final confirmation (public password "universalblue")
# is always manual: a firmware requirement, cannot be automated.
if [ -x /usr/bin/mokutil ] && [ -f /etc/pki/akmods/certs/akmods-ublue.der ]; then
  if mokutil --sb-state 2>/dev/null | grep -q "SecureBoot enabled"; then
    if printf 'universalblue\nuniversalblue\n' | \
       mokutil --import /etc/pki/akmods/certs/akmods-ublue.der; then
      echo "Secure Boot: Universal Blue key staged — on the blue screen of"
      echo "the next reboot: Enroll MOK > password universalblue"
    else
      echo "WARN: mokutil --import failed (MOK not staged)" >&2
    fi
  fi
fi

# --- Mark as done ---
touch /var/lib/fedorapi-firstboot.done

echo "fedorapi first boot done"
