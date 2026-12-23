#!/usr/bin/env bash
# fedorapi ISO payload build — mirrors Bazzite's installer/
# (which follows the "Container-native ISO" v0.1.0 contract):
# turns the published image into a bootable payload (live squashfs +
# anaconda-live + kickstart bootc) consumed by titanoboa.
#
# What the payload adds on top of the published image:
#   1. The CLEAN image in container storage (anaconda installs FROM it
#      via kickstart — the live tweaks below do NOT reach the disk).
#   2. dracut-live + initramfs with dmsquash-live (squashfs boot).
#   3. livesys-scripts (GNOME live session) + anaconda-live (installer).
#   4. EFI binaries (shim/mmx64/gcdx64) in /boot/efi/EFI + i386-pc grub
#      modules (titanoboa assembles the boot chain from there).
#   5. iso.yaml (label + grub entries) and the ublue Secure Boot key.
#   6. Kickstart: bootc source/target + automatic MOK enrollment
#      (public password universalblue) in the install %post.
#   7. Live tweaks: larger tmpfs for /var/tmp (ostree needs it),
#      read-only /var/lib/flatpak, uupd off, steam out of the live
#      (space saving; the installed system comes from the clean image).

set -exo pipefail

BASE_IMAGE=${BASE_IMAGE:?}
INSTALL_IMAGE_PAYLOAD=${INSTALL_IMAGE_PAYLOAD:?}

# bwrap (used by anaconda/live) writes to /proc/sys/user/max_user_namespaces
mount -o remount,rw /proc/sys 2>/dev/null || true

# The build container may not have /var/tmp (the Bluefin base does not
# create it outside boot — systemd-tmpfiles only runs on a booted
# system); the inner podman needs it for temp dirs during pull. Same
# for the /root symlink target (Bazzite does the same).
mkdir -p /var/tmp && chmod 1777 /var/tmp
mkdir -p "$(realpath /root 2>/dev/null || echo /root)"

# --- 1. Clean image in storage (goes into the squashfs; bootc target) ----
podman pull "$INSTALL_IMAGE_PAYLOAD"

# --- 2. Live ISO tools ------------------------------------------------------
dnf -y install \
  dracut-live \
  livesys-scripts \
  anaconda-live \
  shim-x64 grub2-efi-x64 grub2-efi-x64-cdboot grub2-pc \
  libblockdev-btrfs libblockdev-lvm libblockdev-dm udisks2-btrfs \
  gparted

# --- 2b. Installer logo (no Bluefin) ----------------------------------------
# The welcome/anaconda uses the distro logo in /usr/share/pixmaps
# (distro-logo) and the sidebar one in /usr/share/anaconda/pixmaps — the
# payload carried the Bluefin logo (dinosaur, inherited from the base
# image). Replace with the FedoraPI assets shipped in this directory
# (installer/).
# fedora-logo-icon.png is deliberately NOT listed: the live welcome
# (anaconda-live fedora-welcome, Adw.StatusPage iconName) uses it as the
# distro icon and the image ships the official Fedora mark there (the
# infinity logo alone, no wordmark). Overwriting it with the wordmark is
# what showed the wrong art in the welcome window.
for target in /usr/share/pixmaps/distro-logo.png \
            /usr/share/pixmaps/fedora-logo.png \
            /usr/share/pixmaps/system-logo-white.png \
            /usr/share/anaconda/pixmaps/sidebar-logo.png \
            /usr/share/anaconda/pixmaps/product-logo.png; do
  if [ -f "$target" ] && [ -f /src/fedorapi-logo.png ]; then
    cp /src/fedorapi-logo.png "$target"
    echo "installer logo: $target <- fedorapi-logo.png"
  fi
done
gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true

# Live welcome (anaconda-live's fedora-welcome): button and text without
# the product name ("Install" / "install or", per user request), and the
# desktop entry name aligned with the window title.
#
# Pattern-based instead of whole-line exact matches: the previous version
# replaced full literal lines and silently kept the old text whenever
# upstream reworded them (the tested ISO still showed "Install FedoraPI…"
# and "install FedoraPI or"). The leftovers check below makes a future
# upstream change loud in the build log instead of silent.
WELCOME=/usr/share/anaconda/gnome/fedora-welcome
if [ -f "$WELCOME" ]; then
  python3 - "$WELCOME" <<'PYEOF'
import io, re, sys
p = sys.argv[1]
s = io.open(p, encoding="utf-8").read()
orig = s
# Button: "Install <name>…" -> "Install"
s = s.replace("_('Install %s…').replace('%s', osReleaseLineName)", "_('Install')")
# Description: drop the product name ("install <name> or" -> "install or")
s = s.replace("install %s or", "install or")
s = re.sub(r"(description: _\('This live media can be used to install or[^']*'\))\.replace\('%s', osReleaseLineName\)",
           r"\1", s)
if s != orig:
    io.open(p, "w", encoding="utf-8").write(s)
    print("fedora-welcome: strings adjusted (Install / install or)")
else:
    print("WARNING: fedora-welcome strings unchanged (already patched?)")
left = [l.strip() for l in s.splitlines() if "Install %s" in l or "install %s or" in l]
if left:
    print("WARNING: fedora-welcome still has product-name placeholders:")
    for l in left:
        print("  " + l)
PYEOF
fi
WELCOME_DESKTOP=/usr/share/anaconda/gnome/org.fedoraproject.welcome-screen.desktop
if [ -f "$WELCOME_DESKTOP" ]; then
  # Drop the translated Name[xx] entries so every locale falls back to
  # the base name: the dock/top bar must always read "Welcome to FedoraPI".
  # Icon=fedora-logo-icon resolves to the official Fedora mark shipped by
  # the image (icon only, no wordmark) - see section 2b.
  sed -i -e '/^Name\[/d' \
         -e 's/^Name=Welcome to Fedora$/Name=Welcome to FedoraPI/' \
    "$WELCOME_DESKTOP"
fi

# --- 3. Initramfs with live modules -----------------------------------------
# (the image initramfs is "normal"; live needs dmsquash-live
#  to mount the squashfs as root overlay)
KVER="$(rpm -q --queryformat '%{VERSION}-%{RELEASE}.%{ARCH}' kernel-core)"
DRACUT_NO_XATTR=1 dracut -v --force --reproducible --no-hostonly \
  --add "dmsquash-live dmsquash-live-autooverlay" \
  "/usr/lib/modules/${KVER}/initramfs.img" "${KVER}"

# --- 4. GNOME live session ----------------------------------------------------
sed -i "s/^livesys_session=.*/livesys_session=gnome/" /etc/sysconfig/livesys
systemctl enable livesys.service livesys-late.service

# --- 5. EFI binaries where titanoboa expects them -----------------------------
# The shim/grub2 packages install to /usr/lib/efi/*/*/EFI (new atomic
# image convention); titanoboa expects them in /boot/efi/EFI/$VENDOR.
mkdir -p /boot/efi
cp -av /usr/lib/efi/*/*/EFI /boot/efi/
# boot fallback (same step as Bazzite; remove if it breaks the bootloader)
cp -v /boot/efi/EFI/fedora/grubx64.efi /boot/efi/EFI/BOOT/fbx64.efi

# --- 6. iso.yaml ---------------------------------------------------------------
mkdir -p /usr/lib/bootc-image-builder
cp /src/iso.yaml /usr/lib/bootc-image-builder/iso.yaml

# --- 7. Secure Boot key + anaconda kickstart -----------------------------------
mkdir -p /usr/share/ublue-os
curl -fsSL --retry 3 \
  -o /usr/share/ublue-os/sb_pubkey.der \
  https://github.com/ublue-os/akmods/raw/main/certs/public_key.der

# clean image ref/tag (the kickstart writes IT to disk, not the live)
imageref="${INSTALL_IMAGE_PAYLOAD%:*}"
imagetag="${INSTALL_IMAGE_PAYLOAD##*:}"

# Installed-system cmdline: anaconda does NOT apply the image's
# /etc/kernel/cmdline.d to BLS entries (proven in smoke: the installed
# system booted without rhgb nor the Ideapad params). Inject ALL params
# via bootloader --append in the kickstart below.
CMDLINE_APPEND="$(sed -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$/d' /etc/kernel/cmdline.d/10-ideapad.conf | tr '\n' ' ' | sed 's/ *$//')"

cat <<EOF >> /usr/share/anaconda/interactive-defaults.ks

# --- fedorapi ISO: install via bootc of the clean image ----------------------
%pre
mkdir -p /tmp/anaconda_custom_logs
%end

bootc --source-imgref=containers-storage:${imageref}:${imagetag} --target-imgref=${imageref}:${imagetag}
bootloader --append "${CMDLINE_APPEND}"

# NO rootflags here (removed 2026-12-21): Bazzite's workaround assumed a
# btrfs root, but anaconda creates the root as XFS/LVM — with
# rootflags=compress=zstd:1 dracut failed to mount the sysroot
# ([FAILED] Failed to mount sysroot.mount -> emergency mode; proven in
# the smoke test, booted after removing the flag in GRUB). Do not
# reintroduce.

# MOK enrollment of the Universal Blue key (OGC kernel + xone/ryzen_smu
# kmods). Final confirmation is the MokManager blue screen on next
# reboot (public password universalblue) — a firmware requirement,
# cannot be automated.
%post --erroronfail --nochroot --log=/tmp/anaconda_custom_logs/secureboot-enroll-key.log
set -oue pipefail
readonly ENROLLMENT_PASSWORD="universalblue"
readonly SECUREBOOT_KEY="/usr/share/ublue-os/sb_pubkey.der"

# Silent boot: the bootc-generated grub.cfg comes with
# timeout_style=menu + timeout=1 (prints "Booting ...") and does NOT
# read /etc/default/grub. Hide the menu on normal boot; the
# menu_show_once block (updates show the menu once) stays intact.
GRUB_CFG=""
for c in /mnt/sysimage/boot/grub2/grub.cfg; do
  [ -f "\$c" ] && GRUB_CFG="\$c" && break
done
if [ -n "\$GRUB_CFG" ]; then
  # /boot may arrive mounted RO in this %post --nochroot on the real
  # layout (separate /boot partition from autopart; the smoke VM did
  # not have one). sed -i creates its temp file in the same directory
  # -> EROFS, and with set -e + --erroronfail a cosmetic tweak aborted
  # the whole install AFTER bootc had already written the system.
  # Remount RW and, if sed -i still fails, edit via a /tmp copy + cat >
  # (truncate the existing inode, no ./sedXXXX); never abort: without
  # the tweak boot simply keeps bootc's timeout=1.
  mount -o remount,rw /mnt/sysimage/boot 2>/dev/null || true
  mount -o remount,rw /mnt/sysimage 2>/dev/null || true
  if sed -i 's/^set timeout_style=menu/set timeout_style=hidden/; s/^set timeout=1\$/set timeout=0/' "\$GRUB_CFG" 2>/dev/null; then
    echo "silent grub applied: \$GRUB_CFG"
  else
    tmpcfg="\$(mktemp 2>/dev/null || echo /tmp/grub.cfg.\$\$)"
    if sed 's/^set timeout_style=menu/set timeout_style=hidden/; s/^set timeout=1\$/set timeout=0/' "\$GRUB_CFG" > "\$tmpcfg" \
       && cat "\$tmpcfg" > "\$GRUB_CFG" 2>/dev/null; then
      echo "silent grub applied (via tmp+cat): \$GRUB_CFG"
    else
      echo "WARNING: could not edit \$GRUB_CFG (RO boot?) - continuing with bootc timeout"
    fi
    rm -f "\$tmpcfg"
  fi

  # Measured boot: do NOT add `insmod tpm` here — on real hardware PCRs
  # 8/9 are already populated (kernel/shim stub measures without it,
  # 2026-12-22: binary_bios_measurements with PCR8/9 present) and the
  # module may not even exist in the bootupd layout (/boot without
  # x86_64-efi/), which would only print an error at boot. The Fortnite
  # blocker was another, unrecognized MOK key (Ventoy) in the MokList —
  # see memory fedorapi:iso:fortnite-eac-v2-requisitos.
fi

if [[ ! -d "/sys/firmware/efi" ]]; then
  echo "EFI mode not detected. Skipping key enrollment."
  exit 0
fi

if [[ ! -f "\$SECUREBOOT_KEY" ]]; then
  echo "Secure boot key not provided: \$SECUREBOOT_KEY"
  exit 0
fi

mokutil --timeout -1 || :
echo -e "\$ENROLLMENT_PASSWORD\n\$ENROLLMENT_PASSWORD" | mokutil --import "\$SECUREBOOT_KEY" || :
%end
EOF

# --- 8. Live tweaks (do NOT reach the installed system) -------------------------
# live must not try to auto-update itself
systemctl disable uupd.timer 2>/dev/null || true

# live /var/tmp lives on /run (small tmpfs); ostree/bootc needs room to
# unpack during install — bigger tmpfs via mount unit.
# 90% (not 50%): bootc writes each decompressed layer to a temp file in
# /var/tmp (GetRawBlob) — at 50% of RAM it hit ENOSPC on a 6GB VM
# (2026-12-21, smoke test). tmpfs only allocates pages as used, so the
# high limit reserves no RAM: it only avoids the artificial ceiling.
rm -rf /var/tmp
mkdir -p /var/tmp
cat > /etc/systemd/system/var-tmp.mount <<'UNIT'
[Unit]
Description=Larger tmpfs for /var/tmp on live system

[Mount]
What=tmpfs
Where=/var/tmp
Type=tmpfs
Options=size=90%,nr_inodes=1m,x-systemd.graceful-option=usrquota

[Install]
WantedBy=local-fs.target
UNIT
systemctl enable var-tmp.mount

# read-only flatpak on live: avoids tainting files when installing to disk
cat > /etc/systemd/system/var-lib-flatpak.mount <<'UNIT'
[Unit]
Description=/var/lib/flatpak read-only on live system

[Mount]
Type=none
What=/var/lib/flatpak
Where=/var/lib/flatpak
Options=bind,ro

[Install]
WantedBy=multi-user.target
UNIT
systemctl enable var-lib-flatpak.mount

# steam is not used in the live session (~2-4GB saving on the ISO; the
# installed system comes from the clean image, with steam)
dnf -y remove steam steam-devices || true

# live must never run rpm-ostree (image is bootc)
rm -f /usr/bin/rpm-ostree 2>/dev/null || true

# space: clear dnf cache
dnf clean all
