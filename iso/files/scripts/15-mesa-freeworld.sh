#!/usr/bin/env bash
# mesa-freeworld: Vulkan/VAAPI drivers with the H.264/HEVC codecs (user
# decision, Dec 2026: always keep the freeworld drivers, even with
# rpmfusion's version lagging the base — today: mesa 26.3.x on the
# Fedora 45 base vs 26.2.x in rpmfusion-free).
#
# Why it is not in packages.yml: mesa-vulkan-drivers-freeworld CONFLICTS
# with the base mesa-vulkan-drivers and Requires mesa-filesystem = EXACT
# version — with mismatched versions the dnf depsolve fails (that is
# what happened on the first attempt). The rpmfusion-free repo is
# already enabled by the module (nonfree: rpmfusion installs both
# release packages), so the RPMs are reachable.
#
# Two paths:
#   A) clean swap (dnf swap) — when rpmfusion ties the base version
#      (everything resolves with correct deps, no trickery);
#   B) forced path (what runs while there is a lag) — download the RPMs
#      (x86_64 + i686), remove the base drivers with --nodeps and install
#      freeworld with --nodeps: tolerates the version lag (the Vulkan
#      ICD is semi-autonomous from mesa-libs; mesa-filesystem stays at
#      the base version).
#
# i686 is only removed from the base when the freeworld i686 was
# downloaded (32-bit Steam/Proton needs a 32-bit Vulkan driver).
#
# FAIL-SOFT: if rpmfusion lacks the packages, the ISO ships with the
# base mesa (loud WARN in the log).

set -uo pipefail

echo "=== fedorapi mesa-freeworld (H.264/HEVC codecs) ==="

BASE_VK="mesa-vulkan-drivers"
BASE_VA="mesa-va-drivers"
FW_VK="mesa-vulkan-drivers-freeworld"
FW_VA="mesa-va-drivers-freeworld"
ICD="/usr/share/vulkan/icd.d/radeon_icd.x86_64.json"

# --- Path A: clean swap (only when versions tie) ----------------------------
a_ok=1
if dnf -y swap "$BASE_VK" "$FW_VK" >/dev/null 2>&1; then
  # i686 (32-bit Steam/Proton): swap too, if present
  if rpm -q "${BASE_VK}.i686" >/dev/null 2>&1; then
    dnf -y swap "${BASE_VK}.i686" "${FW_VK}.i686" >/dev/null 2>&1 || true
  fi
  if dnf -y install "$FW_VA" >/dev/null 2>&1 \
     || rpm -q "$FW_VA" >/dev/null 2>&1; then
    a_ok=0
  fi
fi

if [ "$a_ok" = 0 ] && [ -f "$ICD" ]; then
  echo "mesa freeworld: clean swap OK ($FW_VK $(rpm -q --queryformat '%{VERSION}-%{RELEASE}' "$FW_VK" 2>/dev/null || echo '?'))"
  exit 0
fi

# --- Path B: forced (version lag) ---------------------------------------------
echo "-- clean swap unavailable (lag?) — forced install"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# download x86_64 + i686 (whatever rpmfusion has)
dnf -y download "$FW_VK" "$FW_VA" --destdir="$TMP" >/dev/null 2>&1 || true
dnf -y download --forcearch=i686 "${FW_VK}.i686" "${FW_VA}.i686" --destdir="$TMP" >/dev/null 2>&1 || true

shopt -s nullglob
RPMS=("$TMP"/*.rpm)
shopt -u nullglob

has_rpm() { ls "$TMP"/$1*.rpm >/dev/null 2>&1; }
VK_X86=0; VK_I686=0; VA_X86=0; VA_I686=0
has_rpm "${FW_VK}-*.x86_64" && VK_X86=1
has_rpm "${FW_VK}-*.i686"   && VK_I686=1
has_rpm "${FW_VA}-*.x86_64" && VA_X86=1
has_rpm "${FW_VA}-*.i686"   && VA_I686=1

if [ $((VK_X86 + VK_I686 + VA_X86 + VA_I686)) -eq 0 ]; then
  echo "WARN: rpmfusion-free has no freeworld packages — ISO ships with the base mesa" >&2
  exit 0
fi

# remove the base drivers ONLY when the corresponding freeworld arrived
# (keep the base i686 if freeworld i686 does not exist — 32-bit Steam)
[ "$VK_X86" = 1 ] && { rpm -q "$BASE_VK" >/dev/null 2>&1 && rpm -e --nodeps "$BASE_VK" || true; }
[ "$VK_I686" = 1 ] && { rpm -q "${BASE_VK}.i686" >/dev/null 2>&1 && rpm -e --nodeps "${BASE_VK}.i686" || true; }
[ "$VA_X86" = 1 ] && { rpm -q "$BASE_VA" >/dev/null 2>&1 && rpm -e --nodeps "$BASE_VA" || true; }
[ "$VA_I686" = 1 ] && { rpm -q "${BASE_VA}.i686" >/dev/null 2>&1 && rpm -e --nodeps "${BASE_VA}.i686" || true; }

# install freeworld (--nodeps: ignores the exact-version Require on
# mesa-filesystem — that is what allows "even while lagging")
if ! rpm -Uvh --nodeps --force "${RPMS[@]}" >"$TMP/rpm.log" 2>&1; then
  echo "WARN: forced rpm failed — ISO ships without freeworld; log:" >&2
  cat "$TMP/rpm.log" >&2
  exit 0
fi

if [ -f "$ICD" ]; then
  echo "mesa freeworld: active ($FW_VK $(rpm -q --queryformat '%{VERSION}' "$FW_VK" 2>/dev/null || echo '?'), base mesa-filesystem: $(rpm -q --queryformat '%{VERSION}' mesa-filesystem 2>/dev/null || echo '?'))"
else
  echo "WARN: radeon ICD not found after the forced install" >&2
fi
exit 0
