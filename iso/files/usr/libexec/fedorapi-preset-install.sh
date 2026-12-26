#!/usr/bin/env bash
# Installs one FedoraPI preset (essential/developer/gaming/full) on demand.
# Invoked through pkexec by ChairLift's Maintenance page actions.
# Usage: fedorapi-preset-install.sh <preset>

set -euo pipefail

PRESET="${1:-}"
case "$PRESET" in
  essential|developer|gaming|full) ;;
  *)
    echo "unknown preset: $PRESET" >&2
    exit 2
    ;;
esac

BASE="/usr/share/fedorapi/presets"
RPMS="$BASE/$PRESET.rpms"
FLATPAKS="$BASE/$PRESET.flatpaks"

if [ -s "$RPMS" ]; then
  # shellcheck disable=SC2046
  dnf -y install $(grep -v '^[[:space:]]*#' "$RPMS" | grep -v '^[[:space:]]*$')
fi

if [ -s "$FLATPAKS" ]; then
  while IFS= read -r app; do
    [ -z "$app" ] && continue
    case "$app" in \#*) continue ;; esac
    flatpak install -y --system flathub "$app" || true
  done < "$FLATPAKS"
fi

echo "preset $PRESET installed"
