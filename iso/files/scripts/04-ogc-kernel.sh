#!/usr/bin/env bash
# OGC kernel (Open Gaming Collective) as the ISO DEFAULT, in place of the
# stock Bluefin base kernel — user decision (Dec 2026).
#
# Same source as Bazzite: Universal Blue-signed RPMs in the
# ghcr.io/ublue-os/akmods image, floating tag ogc-45-x86_64 (always
# points to the latest OGC kernel built for Fedora 45 — 7.3.x-ogc today).
# akmods-extra carries the extra kmods (ryzen_smu for the Ideapad
# 15ALC6 TDP/fan curve) for the SAME kernel version.
#
# The method mirrors build_files/bazzite/03-install-kernel-akmods.sh:
#   1. Download the image layer via the OCI registry API (python3 — the
#      build does not depend on podman/skopeo) and extract kernel-rpms/
#      and rpms/.
#   2. Shim the kernel triggers (rpm-ostree/dracut): inside the build
#      container they cannot really run; the initramfs is generated in
#      step 5.
#   3. Remove the stock kernel packages (--nodeps) and /usr/lib/modules.
#   4. Install the OGC kernel RPMs + kmods (xone; ryzen_smu when the
#      version matches — the latter is soft).
#   5. Restore the triggers and generate the new kernel's initramfs
#      (dracut).
#   6. Clean /boot: stock-kernel artifacts become obsolete; bootloader
#      entries are regenerated at image install/deploy (Bazzite does
#      exactly the same — cleans /boot in the image).
#
# FAIL-HARD on purpose: the kernel is a critical component — if anything
# fails, the build fails with it (an invalid image must not be
# published). The only soft step is ryzen_smu (bonus).
#
# Secure Boot: the OGC kernel is signed with the Universal Blue key.
# With Secure Boot on, enroll the key once on first boot:
#   sudo ujust enroll-secure-boot-key
# Without it the firmware refuses the kernel (does not boot).

set -euo pipefail

AKMODS_REPO="ublue-os/akmods"
AKMODS_EXTRA_REPO="ublue-os/akmods-extra"
AKMODS_TAG="ogc-45-x86_64"

TMP="$(mktemp -d)"

SHIMMED=()
cleanup() {
  local p
  for p in "${SHIMMED[@]}"; do
    [ -f "$p.bak" ] && mv -f "$p.bak" "$p"
  done
  rm -rf "$TMP"
}
trap cleanup EXIT

echo "=== fedorapi OGC kernel (Open Gaming Collective) ==="

# --- 1. Download and extract kernel-rpms + rpms from the OCI image --------
# Minimal registry client (anonymous pull token + manifest + blob).
# We only extract the prefixes we care about; the rest of the layer is
# ignored.
fetch_image() { # fetch_image <repo> <dest>
  python3 - "$AKMODS_TAG" "$1" "$2" <<'PYEOF'
import json, os, sys, tarfile, urllib.request

tag, repo, dest = sys.argv[1], sys.argv[2], sys.argv[3]
base = "https://ghcr.io"

def open_url(url, accept=None, token=None):
    req = urllib.request.Request(url)
    if accept:
        req.add_header("Accept", accept)
    if token:
        req.add_header("Authorization", "Bearer " + token)
    return urllib.request.urlopen(req, timeout=60)

with open_url(f"{base}/token?scope=repository:{repo}:pull") as r:
    token = json.load(r)["token"]

accept = (
    "application/vnd.oci.image.index.v1+json,"
    "application/vnd.docker.distribution.manifest.list.v2+json,"
    "application/vnd.oci.image.manifest.v1+json,"
    "application/vnd.docker.distribution.manifest.v2+json"
)
with open_url(f"{base}/v2/{repo}/manifests/{tag}", accept, token) as r:
    manifest = json.load(r)

# multi-arch index -> pick amd64 (the ISO is x86_64)
if "manifests" in manifest:
    amd64 = next(
        m for m in manifest["manifests"]
        if m.get("platform", {}).get("architecture") == "amd64"
    )
    with open_url(f"{base}/v2/{repo}/manifests/{amd64['digest']}", accept, token) as r:
        manifest = json.load(r)

os.makedirs(dest, exist_ok=True)
for layer in manifest["layers"]:
    media = layer.get("mediaType", "")
    mode = "r|gz" if "gzip" in media else ("r|zstd" if "zstd" in media else "r|")
    with open_url(f"{base}/v2/{repo}/blobs/{layer['digest']}", None, token) as r:
        with tarfile.open(fileobj=r, mode=mode) as tf:
            for member in tf:
                if member.name.startswith(("kernel-rpms/", "rpms/")):
                    tf.extract(member, dest, filter="tar")
PYEOF
  echo "image $1 ($AKMODS_TAG) extracted to $2"
}

fetch_image "$AKMODS_REPO" "$TMP/akmods"
fetch_image "$AKMODS_EXTRA_REPO" "$TMP/akmods-extra"

# --- 2. Shim the kernel triggers -------------------------------------------
# (same technique as Bazzite: the triggers cannot run at build time)
for f in 05-rpmostree.install 50-dracut.install; do
  p="/usr/lib/kernel/install.d/$f"
  if [ -f "$p" ]; then
    mv "$p" "$p.bak"
    printf '#!/bin/sh\nexit 0\n' > "$p"
    chmod +x "$p"
    SHIMMED+=("$p")
  fi
done

# --- 3. Remove the stock kernel ---------------------------------------------
echo "-- removing stock kernel"
for pkg in kernel kernel-core kernel-modules kernel-modules-core \
           kernel-modules-extra kernel-tools-libs kernel-tools; do
  if rpm -q "$pkg" >/dev/null 2>&1; then
    # WARNING: `rpm --erase`/`rpm -e` — NEVER `rpm -erase` (single dash):
    # rpm parses it as a short-flag cluster and `-r` becomes --root with
    # the package name as its value ("arguments to --root must begin
    # with /")
    rpm -e --nodeps "$pkg"
  fi
done
rm -rf /usr/lib/modules

# --- 4. Install OGC kernel + kmods -------------------------------------------
echo "-- installing OGC kernel ($AKMODS_TAG)"
KR="$TMP/akmods/kernel-rpms"
dnf -y install \
  "$KR"/kernel-[0-9]*.rpm \
  "$KR"/kernel-core-*.rpm \
  "$KR"/kernel-modules-*.rpm \
  "$KR"/kernel-devel-*.rpm
# (the kernel-devel-* glob also matches kernel-devel-matched, same as
#  Bazzite — needed for akmods built in the future)

# install_kmods <name-pattern> <dir...> — installs ALL RPMs whose name
# matches the pattern (xone needs the kmod + kmod-common together).
install_kmods() { # <pattern> <dir...>
  local filter="$1"; shift
  local found=() d f
  for d in "$@"; do
    [ -d "$d" ] || continue
    for f in "$d"/*.rpm; do
      [ -f "$f" ] || continue
      case "$(basename "$f")" in
        *"$filter"*) found+=("$f") ;;
      esac
    done
  done
  if [ "${#found[@]}" -gt 0 ]; then
    dnf -y install "${found[@]}"
    echo "kmods installed: ${found[*]##*/}"
    return 0
  fi
  return 1
}

# xone (wireless Xbox controllers) — same tag as the kernel, guaranteed version
install_kmods "xone" "$TMP/akmods/rpms/kmods" "$TMP/akmods/rpms/common" \
  || echo "WARN: kmod-xone not found in the akmods image" >&2

# kernel-tools/tools-libs: the erase above removed the base's; reinstall
# from the Fedora repo. The --exclude is essential: there is NO
# kernel-tools built for the OGC kernel — if the package required an
# exact-version kernel-core, dnf would bring the STOCK kernel back
# (killing the OGC). With the exclude, the install fails and the WARN
# moves on without touching the kernel. The verification right below
# guarantees whatever happens next.
dnf -y install kernel-tools \
  --exclude=kernel --exclude=kernel-core --exclude=kernel-modules \
  --exclude=kernel-modules-core --exclude=kernel-modules-extra \
  --exclude=kernel-devel --exclude=kernel-devel-matched --exclude=kernel-headers \
  || echo "WARN: kernel-tools not reinstalled (exclude protected the OGC kernel)" >&2

# final guarantee: the OGC kernel must be the ONLY installed kernel-core
for k in $(rpm -q --queryformat '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core | grep -v ogc || true); do
  echo "-- stock kernel reappeared ($k) — removing" >&2
  for p in kernel kernel-core kernel-modules kernel-modules-core \
           kernel-modules-extra kernel-devel kernel-devel-matched; do
    rpm -q "${p}-${k}" >/dev/null 2>&1 && rpm -e --nodeps "${p}-${k}" || true
  done
  rm -rf "/usr/lib/modules/${k}" 2>/dev/null || true
done

# ryzen_smu (Ideapad TDP/fan curve) — from akmods-extra, only if the
# kernel version matches (floating tags may lag between images). The
# SIGNED pre-built (ublue kernel) lives in rpms/kmods/; rpms/extra/ only
# carries akmod source (DKMS compiles without the ublue key -> module
# rejected under module.sig_enforce=1: "Key was rejected by service",
# smoke 2026-12-21).
KVER="$(rpm -q --queryformat '%{VERSION}-%{RELEASE}.%{ARCH}' kernel-core)"
SMU_RPM=""
for d in "$TMP/akmods-extra/rpms/kmods" "$TMP/akmods-extra/rpms/kmods-extra" "$TMP/akmods-extra/rpms/extra"; do
  [ -d "$d" ] || continue
  for f in "$d"/*ryzen_smu*.rpm; do
    [ -f "$f" ] || continue
    case "$(basename "$f")" in
      *"$KVER"*) SMU_RPM="$f" ;;
    esac
  done
done
if [ -n "$SMU_RPM" ]; then
  dnf -y install "$SMU_RPM" \
    && echo "kmod-ryzen_smu installed (Ideapad TDP/fan curve)"
else
  echo "NOTE: no kmod-ryzen_smu build for $KVER — ryzenadj stays without SMU"
fi

# --- 5. Restore triggers + initramfs ------------------------------------------
for p in "${SHIMMED[@]}"; do
  [ -f "$p.bak" ] && mv -f "$p.bak" "$p"
done
SHIMMED=()

echo "-- generating OGC kernel initramfs"
DRACUT_NO_XATTR=1 dracut --no-hostonly --reproducible \
  -f "/usr/lib/modules/${KVER}/initramfs.img"
chmod 0600 "/usr/lib/modules/${KVER}/initramfs.img"

# --- 6. Clean /boot (stock-kernel artifacts) -----------------------------------
find /boot -mindepth 1 -delete 2>/dev/null || true

echo "OGC kernel installed: $KVER"
echo "Secure Boot? Enroll the Universal Blue key on first boot:"
echo "  sudo ujust enroll-secure-boot-key"
