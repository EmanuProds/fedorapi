#!/usr/bin/env bash
# Sunshine KMS capture: grant CAP_SYS_ADMIN to the binary so it captures
# via KMS/DRM directly instead of the xdg-desktop-portal screencast,
# which prompts for permission on every session (the prompt in the
# owner's screenshot). Trade-off accepted by the owner (same as
# Bazzite): the binary can read the screen without per-session consent.

set -uo pipefail

echo "=== fedorapi sunshine KMS caps ==="

if [ -x /usr/bin/sunshine ]; then
  if setcap 'cap_sys_admin,cap_sys_nice=ep' /usr/bin/sunshine; then
    echo "sunshine KMS caps applied:"
    getcap /usr/bin/sunshine || true
  else
    echo "WARN: setcap failed for sunshine (continuing; portal prompt will appear)"
  fi
else
  echo "sunshine binary absent, skipping KMS caps"
fi
