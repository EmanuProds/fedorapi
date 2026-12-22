#!/usr/bin/env bash
# fedorapi-iso-priv.sh — privileged wrapper for the ISO pipeline (local
# runner fedorapi-notebook). INSTALL (once, see runner/README.md):
#   sudo install -D -m 0755 -o root -g root runner/fedorapi-iso-priv.sh \
#     /usr/local/libexec/fedorapi-iso-priv.sh
#
# WHY THIS SCRIPT EXISTS: the ISO build requires root — the payload uses
# `podman build --cap-add sys_admin` (build.sh mounts internal
# filesystems) and titanoboa runs `podman run --cap-add sys_admin` with
# the image from the ROOT PODMAN storage (BTRFS loop bind-mounted onto
# /var/lib/containers/storage). Instead of granting sudo to a battery of
# binaries, the sudoers allows ONLY this script (root-owned, fixed
# subcommands): see runner/fedorapi-iso.sudoers.
#
# WARNING: when updating this file in the repo, REINSTALL
# (runner/install.sh) — the copy in /usr/local/libexec is static.
#
# Subcommands:
#   mount-storage                        creates/mounts the 110G BTRFS loop
#                                        (sparse) + bind onto the root
#                                        podman storage. Self-healing: cleans
#                                        orphan mounts/loops first.
#   build-payload <tag> <workspace>      builds the ISO payload (root
#                                        podman, cap sys_admin, TMPDIR on
#                                        the loop for compressed layers).
#   titanoboa <img> <outdir> <uid:gid>   converts the payload into an ISO
#                                        (vendored build_iso.sh inside a
#                                        fedora container); PRINTS only the
#                                        ISO path to stdout.
#   umount-storage                       unmounts, detaches the loop and
#                                        deletes the .img (frees disk).
#                                        Idempotent.
#   status                               read-only diagnostics.

set -euo pipefail

IMG_FILE=/mnt/podman-storage.img
MNT=/mnt/podman-storage
LOOP_FILE=/run/fedorapi-iso-loop
TITANOBOA_BUILD_ISO=/usr/local/libexec/fedorapi-titanoboa-build_iso.sh

cleanup_stale() {
  # Idempotent: cleans leftovers from interrupted runs (a reboot
  # mid-build leaves dangling mounts/loops).
  if mountpoint -q /var/lib/containers/storage 2>/dev/null; then
    umount /var/lib/containers/storage 2>/dev/null || true
  fi
  if mountpoint -q "$MNT" 2>/dev/null; then
    umount "$MNT" 2>/dev/null || true
  fi
  if [ -f "$LOOP_FILE" ]; then
    local loop
    loop="$(cat "$LOOP_FILE" 2>/dev/null || true)"
    if [ -n "$loop" ] && [ -b "$loop" ]; then
      losetup -d "$loop" 2>/dev/null || true
    fi
    rm -f "$LOOP_FILE"
  fi
}

case "${1:-}" in
  mount-storage)
    cleanup_stale
    truncate -s 110G "$IMG_FILE"
    mkfs.btrfs -f -m single -d single "$IMG_FILE"
    # Reset the ROOT podman storage (on the user's machine it should be
    # empty — everyday podman is rootless; this only affects
    # `sudo podman`). Same sequence as Bazzite's build_iso.yml.
    podman system reset --force
    systemctl stop podman.service || true
    LOOP="$(losetup --find --show --direct-io=on "$IMG_FILE")"
    mkdir -p "$MNT"
    mount -o compress-force=zstd:2,discard=async,noatime "$LOOP" "$MNT"
    mkdir -p "$MNT/storage" "$MNT/tmp"
    # The original root-storage dir must exist for the bind mount.
    mkdir -p /var/lib/containers/storage
    mount --bind "$MNT/storage" /var/lib/containers/storage
    echo "$LOOP" > "$LOOP_FILE"
    systemctl start podman.service || true
    ;;

  build-payload)
    TAG="${2:?usage: build-payload <tag> <workspace>}"
    WORKSPACE="${3:?usage: build-payload <tag> <workspace>}"
    # TMPDIR inside the loop: build layers staged on BTRFS (zstd:2)
    # instead of uncompressed /var/tmp on /.
    # --network=host: MANDATORY on the user's Fedora — the ROOT podman
    # bridge + firewalld blocks container NAT/forwarding (build.sh's
    # inner pull timed out on ghcr.io; the outer pull, on the host
    # network, worked). On GitHub-hosted runners the bridge works and
    # the flag would be unnecessary.
    env TMPDIR="$MNT/tmp" podman build \
      --network=host \
      --cap-add sys_admin --security-opt label=disable \
      --build-arg BASE_IMAGE="ghcr.io/emanuprods/fedorapi:${TAG}" \
      --build-arg INSTALL_IMAGE_PAYLOAD="ghcr.io/emanuprods/fedorapi:${TAG}" \
      -t localhost/fedorapi-iso-payload:latest \
      "$WORKSPACE/installer/"
    ;;

  titanoboa)
    CTR_IMAGE="${2:?usage: titanoboa <img> <outdir> <uid:gid>}"
    OUTDIR="${3:?usage: titanoboa <img> <outdir> <uid:gid>}"
    UIDGID="${4:?usage: titanoboa <img> <outdir> <uid:gid>}"
    if [ ! -f "$TITANOBOA_BUILD_ISO" ]; then
      echo "ERROR: $TITANOBOA_BUILD_ISO missing — run runner/install.sh" >&2
      exit 1
    fi
    mkdir -p "$OUTDIR"
    # One ISO at a time in the output dir (avoids piling up ~10GB/run).
    rm -f "$OUTDIR"/*.iso "$OUTDIR"/*-CHECKSUM
    {
      # Same invocation as titanoboa's main.sh (pin cb43b4bd): the
      # build_iso.sh runs INSIDE a fedora container with the payload
      # mounted at /rootfs and the output dir at /output.
      # --network=host: build_iso.sh's dnf install needs network —
      # same root-bridge + firewalld problem (see build-payload).
      podman run --rm -i \
        --network=host \
        --cap-add sys_admin --security-opt label=disable \
        -v "$TITANOBOA_BUILD_ISO":/src/build_iso.sh:ro \
        --mount "type=image,source=${CTR_IMAGE},dst=/rootfs" \
        -v "$OUTDIR":/output \
        quay.io/fedora/fedora:latest /src/build_iso.sh
      ISO="$(realpath "$OUTDIR"/*.iso 2>/dev/null | head -1 || true)"
      if [ -z "$ISO" ]; then
        echo "ERROR: no .iso generated in $OUTDIR" >&2
        exit 1
      fi
      chown "$UIDGID" "$ISO"
    } >&2
    echo "$ISO"
    ;;

  umount-storage)
    umount /var/lib/containers/storage 2>/dev/null || true
    umount "$MNT" 2>/dev/null || true
    if [ -f "$LOOP_FILE" ]; then
      LOOP="$(cat "$LOOP_FILE" 2>/dev/null || true)"
      if [ -n "$LOOP" ] && [ -b "$LOOP" ]; then
        losetup -d "$LOOP" 2>/dev/null || true
      fi
      rm -f "$LOOP_FILE"
    fi
    # Delete the sparse .img (frees the ~30GB actually used by the build).
    rm -f "$IMG_FILE"
    systemctl start podman.service || true
    ;;

  status)
    echo "== mounts =="
    if mountpoint -q /var/lib/containers/storage 2>/dev/null; then
      echo "  /var/lib/containers/storage: MOUNTED (active loop)"
    else
      echo "  /var/lib/containers/storage: free"
    fi
    if mountpoint -q "$MNT" 2>/dev/null; then
      echo "  $MNT: MOUNTED"
    else
      echo "  $MNT: free"
    fi
    echo "== loops on $IMG_FILE =="
    losetup -j "$IMG_FILE" 2>/dev/null || echo "  (none)"
    echo "== disk / =="
    df -h / | tail -1
    if [ -f "$IMG_FILE" ]; then
      du -sh "$IMG_FILE" 2>/dev/null || true
    fi
    ;;

  *)
    echo "usage: $0 {mount-storage|build-payload <tag> <workspace>|titanoboa <img> <outdir> <uid:gid>|umount-storage|status}" >&2
    exit 2
    ;;
esac
