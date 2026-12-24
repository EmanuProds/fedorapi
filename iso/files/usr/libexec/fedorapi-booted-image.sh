#!/usr/bin/env bash
# Writes the booted-image marker (/run/ublue-os/booted-image) that tools
# such as ChairLift read to learn the REAL running ref/tag - the baked
# image-info.json carries a static "stable" tag on every build.
# Format: one line, transport-free reference (ghcr.io/org/img:tag),
# e.g. ghcr.io/emanuprods/fedorapi:develop.

set -uo pipefail

boot_path="$(sed -n 's/.*ostree=\([^ ]*\).*/\1/p' /proc/cmdline 2>/dev/null)"
deploy="$(readlink -f "$boot_path" 2>/dev/null)"
ref="$(sed -n 's/^container-image-reference=//p' "${deploy}.origin" 2>/dev/null | head -n 1)"
[ -n "$ref" ] || exit 0

ref="${ref#*:}"
ref="${ref#docker://}"
mkdir -p /run/ublue-os
printf '%s\n' "$ref" > /run/ublue-os/booted-image
