#!/usr/bin/env bash
# Switches the booted FedoraPI edition (standard/custom) while keeping
# the current stream (stable/develop). Invoked through pkexec.

set -euo pipefail

TARGET="${1:-}"
case "$TARGET" in
  standard|custom) ;;
  *)
    echo "unknown edition: $TARGET" >&2
    exit 2
    ;;
esac

# Detect the current stream from the booted image reference.
REF=""
if [ -r /run/ublue-os/booted-image ]; then
  REF="$(cat /run/ublue-os/booted-image 2>/dev/null || true)"
fi
if [ -z "$REF" ]; then
  boot_path="$(sed -n 's/.*ostree=\([^ ]*\).*/\1/p' /proc/cmdline 2>/dev/null)"
  deploy="$(readlink -f "$boot_path" 2>/dev/null)"
  REF="$(sed -n 's/^container-image-reference=//p' "${deploy}.origin" 2>/dev/null | head -n 1)"
  REF="${REF#*:}"
  REF="${REF#docker://}"
fi

STREAM="stable"
case "$REF" in
  *develop*) STREAM="develop" ;;
esac

if [ "$TARGET" = "standard" ]; then
  if [ "$STREAM" = "develop" ]; then
    IMAGE="ghcr.io/emanuprods/fedorapi:develop"
  else
    IMAGE="ghcr.io/emanuprods/fedorapi:stable"
  fi
else
  if [ "$STREAM" = "develop" ]; then
    IMAGE="ghcr.io/emanuprods/fedorapi:custom-develop"
  else
    IMAGE="ghcr.io/emanuprods/fedorapi:custom"
  fi
fi

echo "switching edition to $TARGET ($STREAM): $IMAGE"
bootc switch "$IMAGE"
echo "edition switch staged; reboot to apply"
