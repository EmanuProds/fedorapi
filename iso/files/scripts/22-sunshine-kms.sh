#!/usr/bin/env bash
# Sunshine KMS capture: grant CAP_SYS_ADMIN to the binary so it captures
# via KMS/DRM directly instead of the xdg-desktop-portal screencast,
# which prompts for permission on every session (the prompt in the
# owner's screenshot). Trade-off accepted by the owner (same as
# Bazzite): the binary can read the screen without per-session consent.

set -uo pipefail

echo "=== fedorapi sunshine KMS capture ==="

if [ -x /usr/bin/sunshine ]; then
  # 1. Grant CAP_SYS_ADMIN so KMS/DRM capture works without the
  #    per-session XDG Desktop Portal confirmation prompt.
  if setcap 'cap_sys_admin,cap_sys_nice=ep' /usr/bin/sunshine; then
    echo "sunshine KMS caps applied:"
    getcap /usr/bin/sunshine || true
  else
    echo "WARN: setcap failed for sunshine (continuing; portal prompt may appear)" >&2
  fi

  # 2. Force KMS capture by default. Without this, Sunshine picks the
  #    portal backend on Wayland/GNOME and prompts for permission.
  #    Seeded into the skel so every new user inherits it, and also
  #    written to /etc/sunshine for the system-wide config (legacy
  #    phase 04/12 flow).
  for SUNSHINE_CONF_DIR in /etc/skel/.config/sunshine /etc/sunshine; do
    mkdir -p "$SUNSHINE_CONF_DIR"
    if [ ! -f "$SUNSHINE_CONF_DIR/sunshine.conf" ]; then
      cat > "$SUNSHINE_CONF_DIR/sunshine.conf" <<'EOF'
# fedorapi: force KMS capture (no per-session portal prompt on Wayland)
capture = kms
EOF
      chmod 644 "$SUNSHINE_CONF_DIR/sunshine.conf"
      echo "sunshine.conf seeded with capture = kms in $SUNSHINE_CONF_DIR"
    else
      # Ensure capture = kms is present even if a config already exists.
      if ! grep -qE '^[[:space:]]*capture[[:space:]]*=' "$SUNSHINE_CONF_DIR/sunshine.conf"; then
        printf '\ncapture = kms\n' >> "$SUNSHINE_CONF_DIR/sunshine.conf"
        echo "capture = kms appended to $SUNSHINE_CONF_DIR/sunshine.conf"
      fi
    fi
  done
else
  echo "sunshine binary absent, skipping KMS setup"
fi
