# fedorapi-iso — removal list (and suggestions)

This file records everything that was **removed** from the image, what is
**kept but hidden**, what you decided to **keep** and **suggestions**
for what else can be removed.

Where each removal happens:

| Where | What it covers |
|---|---|
| `recipes/packages.yml` (`remove:`) | Packages guaranteed in the Bluefin/uBlue base: `fish`, `zsh`, `htop`, `vim`, `firefox-langpacks`, `borgbackup` |
| `files/scripts/02-removals.sh` | Everything else, conditionally (only removes if installed — does not break the build). 104 packages |
| `lists/removals.txt` | Readable mirror of the script list. **Edit both together** |

---

## 1. Removed — confirmed by you

| Package | Reason / substitute |
|---|---|
| `fedora-bookmarks` | Fedora default bookmarks |
| `fedora-chromium-config` + `-gnome` | Chromium config (won't be used) |
| `firefox` + `firefox-langpacks` | No Firefox RPM. Browsers = Chrome/Edge (flatpak) |
| `gnome-shell-extension-background-logo` | Aesthetic background logo |
| `gnome-software` + `gnome-software-rpm-ostree` | Store replaced by Bazaar (Bluefin already does this) |
| `yelp` | GNOME help/documentation |
| `gnome-terminal` | Replaced by **Ghostty** |
| `htop` | Replaced by **btop** |
| `vim` | Replaced by **nano** (the base `vim-minimal` can stay if something depends on it — no problem) |
| `fish`, `zsh` | Alternative shells — only bash remains |
| `gnome-maps` | GNOME Maps |
| `gnome-calls` | Calls |
| `gnome-contacts` | Contacts |
| `boxes` (GNOME Boxes) | Replaced by **virt-manager** |
| `rhythmbox` | Default music player |
| `cheese` (GNOME Cheese) | Camera app |
| `evince` + `-thumbnailer` + `-previewer` | Replaced by **Papers** (default PDF) |
| `libreoffice` and modules (calc/writer/impress/core/langpacks) | Office suite — you don't use it |
| All GNOME games | `gnome-sudoku`, `gnome-mines`, `gnome-chess`, `iagno`, `aisleriot`, `five-or-more`, `four-in-a-row`, `gnome-mahjongg`, `gnome-tetravex`, `gnome-klotski`, `gnome-robots`, `gnome-nibbles`, `gnome-letters`, `gnome-taquin`, `gnome-turtle`, `gnome-quadrapassel`, `gnome-2048` |
| `borgbackup` | Duplicate backup — **chose `restic`** (stays in `install:`) |

### Sources and input of other languages — remove (keep only pt-BR/en)

- uBlue base Asian fonts: `google-noto-sans-cjk-fonts`, `-balinese-`, `-javanese-`, `-sundanese-` (and `-egyptian-hieroglyphs-`, from the same regional group — also not pt/en).
- Silverblue 45 Asian fonts (`-vf` variants): CJK (sans/serif/mono), khmer, lao, thai, bengali, devanagari, kannada, malayalam, tamil, telugu, oriya, sinhala, myanmar, mongolian, tibetan, arabic, hebrew, armenian, georgian (sans + serif where available).
- Asian input methods: `ibus-mozc`, `mozc`, `ibus-unikey`, `ibus-anthy`, `ibus-chewing`, `ibus-hangul`, `ibus-libpinyin`.
- Asian langpacks: `langpacks-ja`, `-ko`, `-zh_CN`, `-zh_TW`, `-th`, `-vi`.

Intentionally left out: `google-noto-sans-ethiopic-*` (Ethiopia — Africa, not Asia). If you want to remove it too, just add it to the list.

## 2. Kept installed, but HIDDEN from the menu

The program works (terminal, extension, command), it just doesn't appear in the app list. Done with `NoDisplay=true` in the `.desktop` file in `files/usr/share/applications/`:

| Program | Why keep it | File |
|---|---|---|
| `gnome-system-monitor` | Its resource extension depends on it. **Note:** Bluefin excludes this package — that's why it entered the `install:` of `packages.yml` | `org.gnome.SystemMonitor.desktop` |
| `btop` | Terminal process monitor (in place of htop) | `btop.desktop` |
| `nano` | Terminal text editor (in place of vim) | `nano.desktop` |

## 3. Kept by your decision (DO NOT remove)

| Package | Note |
|---|---|
| `gnome-calendar`, `gnome-weather`, `gnome-clocks` | Default apps you want to keep |
| `deja-dup` | Backup with UI — kept even with `restic` on terminal |
| `document-scanner` | Scanner — kept (`simple-scan` also remains; if you want, you can remove one of them later) |
| `adcli`, `krb5-workstation`, `sssd-nfs-idmap`, `oddjob-mkhomedir`, `autofs`, `samba-winbind-clients`, `samba-winbind-modules` | Active Directory kept |
| `intel-vaapi-driver`, `intel-media-driver` | See Fortnite section below |

## 4. Epic Games Launcher / Fortnite — why the "Intel driver" stays

Summary of research (persistent memory had no record; confirmed on your local Fedora and the official guide):

- Your current system has `intel-media-driver`, `libva-intel-driver` and `libva-intel-media-driver` installed, despite the GPU being AMD Vega 7 — consistent with your experience that Fortnite doesn't run without them.
- The official Fortnite on Linux guide (Epic/EAC v2, released Dec 2026) requires the **`intel_iommu=on` kernel parameter even on AMD**. The flag doesn't configure anything on AMD hardware — the anti-cheat just checks it's present. The real IOMMU is AMD-Vi, enabled in BIOS.
- That's why the ISO keeps `intel-vaapi-driver` + `intel-media-driver` in `install:` (harmless on AMD: just an unused VAAPI driver) and `files/etc/kernel/cmdline.d/10-ideapad.conf` already has: `intel_iommu=on`, `iommu.passthrough=0`, `lockdown=integrity`, `sysctl.kernel.kexec_load_disabled=1` (plus the Ideapad parameters).

**Still missing to play (BIOS, can't be done from ISO):** Secure Boot on with recognized keys, TPM 2.0 on and IOMMU (AMD-Vi) on in BIOS.

**Epic Games Launcher on the ISO — resolved (official AppImage):** Dec 2026 research confirms Epic does **not publish an official `.rpm`** — for Fedora 43+ the supported channel is the **AppImage** (the `.deb` is Ubuntu/Debian only; the official page lists exactly that). There's an updated community RPM (DXVSI/egl-fedora, 0.130.0 for FC45) and community flatpak on Flathub (`com.epicgames.launcher`), but neither is official/signed by Epic — so neither was used. The chosen integration (`files/scripts/03-epic.sh`): downloads the official AppImage at build time to `/opt/fedorapi/` and installs the `/usr/bin/epic-games-launcher` wrapper, which on first run copies the AppImage to `~/.Applications/` and then runs that copy — so the **launcher auto-update works** even on the immutable system (on `/usr` read-only it would fail). The `.desktop` is in `files/usr/share/applications/epic-games-launcher.desktop`. Notes: version 0.139.0 was active during research; the launcher is **Preview/beta** and updates almost daily (the copy in `~/Applications` receives updates, the embedded one stays as backup); the launcher downloads GE-Proton on its own on first game installation.

## Kernel OGC (Bazzite) — evaluation: dev and everyday use

**Verdict: does not disrupt development or everyday use, by design.** The OGC kernel is the Fedora kernel of the same version + gaming patches reviewed "upstream-first" by the Open Gaming Collective, signed by the Universal Blue key. It's the kernel used daily by Bazzite desktop users. Dev tools (gcc/go/uv/podman/docker/vm) run in userspace/containers and don't depend on a custom kernel; on this hardware (AMD integrated, no NVIDIA/DKMS) there's no external module to recompile. Honest caveats: (1) kernel update cadence now follows OGC/Bazzite builds, not the Fedora pipeline — our weekly CI rebuilds the image and ostree rollback covers isolated regression; (2) with Secure Boot on, you need to enroll the Universal Blue key (MOK) once on first boot — `ujust enroll-secure-boot-key` on Bluefin; (3) enable **only after testing the image in VM**.

**State on the custom ISO (Dec 2026): ENABLED — it's the default kernel.** The user decided OGC should enter the custom ISO by default, in place of the stock kernel. `files/scripts/04-ogc-kernel.sh` implements the swap mirroring Bazzite's `build_files/bazzite/03-install-kernel-akmods.sh`: downloads the `ghcr.io/ublue-os/akmods:ogc-45-x86_64` image layer (floating tag = latest OGC kernel of F45) via the OCI registry API (python3, no podman/skopeo at build), shims kernel triggers, removes stock kernel (`--nodeps`), installs OGC RPMs + kmods (xone and ryzen_smu) from the SAME tag, regenerates initramfs (dracut) and cleans `/boot` (entries regenerated at install/deploy — same as Bazzite). The BlueBuild akmods module was removed from the custom recipe because of this: kmods must come from the same tag as the OGC kernel, not from the stock kernel. OGC kernel bonus: winesync/ntsync and better driver tracking; the recognized signed key helps with Fortnite's EAC; and the pre-built `kmod-ryzen_smu` (akmods-extra) unlocks ryzenadj's SMU functions (15ALC6 TDP/fan curve). **The lean ISO keeps the stock Bluefin kernel untouched** — no akmods module, no gaming kmods (`xone`/`ryzen_smu` stay in the custom edition and in post-install options). **Secure Boot caveat:** enroll the Universal Blue key via MOK on first boot (`sudo ujust enroll-secure-boot-key`).

## Bazzite packages added (Group A approved)

Directly from Fedora 45 repos (verified with `dnf list --available`): `umu-launcher`, `vkbasalt`, `vulkan-tools`, `protontricks` (RPM), `lsfg-vk` (requires paid Lossless Scaling), `mesa-vulkan-drivers-freeworld`, `inputplumber` (service enabled in `systemd.yml`), `xone`, `tuned`, `tuned-ppd`, `bees`, `duperemove` (installed; dedupe services need their own config file before enabling). **Dec 2026 update:** `ryzenadj` entered (COPR shdwchn10) and the pre-built `kmod-ryzen_smu` for the OGC kernel comes via 04-ogc-kernel.sh (akmods-extra). `latencyflex` was added at user request (COPR `kylegospo/LatencyFleX`, only one with F45 build), but was subsequently removed at his decision — **follow the Bazzite pattern**, which removed it in 43 (upstream EOL project, replaced by AMD Anti-Lag). `obs-vkcapture` stays OUT (bazzite-org COPR has no F45 build and was not requested). Not applicable to Ideapad (handheld/screen): SteamOS-Manager, OpenGamepadUI, PowerStation, Gaming Mode, HDR/VRR, ROCm.

**Mesa:** 3D/games identical to Bazzite 45 (base Fedora 45 mesa — Bazzite doesn't swap Mesa). The **codec drivers are freeworld ALWAYS** (user decision, Dec 2026): `mesa-vulkan-drivers-freeworld` + `mesa-va-drivers-freeworld` from rpmfusion-free add H.264/HEVC decode+encode (standard Fedora only brings VP9/AV1/JPEG). Since freeworld conflicts with the base driver and requires an exact mesa-filesystem version (rpmfusion lags: 26.2.x vs 26.3.x base), installation leaves packages.yml and goes to `files/scripts/15-mesa-freeworld.sh`: forced path (`rpm --nodeps`) while there's a lag — Vulkan ICD 26.2.x coexisting with mesa-libs 26.3.x (the ICD is semi-autonomous) — and automatic clean swap when rpmfusion ties the version. i686 (Steam 32-bit) is only removed if freeworld i686 exists.

## 5. Essential packages added/guaranteed

These were missing from your local Fedora (previous analysis) and are now in `install:` of `packages.yml` (some already come from Bluefin — they stay on the list to guarantee even if the base changes one day):

`bootc`, `containerd`, `gnome-system-monitor`, `papers` (+ thumbnailer, previewer, nautilus), `btop`, `nano`, `lm_sensors`, `nvtop`, `powertop`, `fzf`, `just`, `rclone`, `restic`, `wireguard-tools`, `smartmontools`, `intel-vaapi-driver`, `intel-media-driver`

---

## 6. Remaining suggestions — for you to confirm later

Nothing here has been removed yet. If you agree, just move the name to `lists/removals.txt` **and** to the array in `02-removals.sh` (or uncomment in `remove:` of `packages.yml`).

### Probably you don't use (apps)

| Package | What it is | Why we suggest it |
|---|---|---|
| `gnome-tour` | Welcome tour | Only serves on first use |

### Niche (only remove if you're sure)

`bcache-tools` (old disk cache), `cryfs`/`fuse-encfs` (legacy folder encryption), `davfs2` (WebDAV), `usbip` (USB over network), `waypipe` (screen forwarding), `evtest` (test keyboard/mouse), `foo2zjs` and `printer-driver-brlaser` (specific printer drivers — only remove if you don't have one of them).

## 7. DO NOT remove (would break the system or ISO)

| Package | Why |
|---|---|
| `gnome-system-monitor` | Confirmed: its extension depends on it. Only stays hidden |
| `intel-vaapi-driver`, `intel-media-driver` | Epic/Fortnite — even with AMD GPU |
| Active Directory packages (section 3) | Your decision: keep |
| `document-scanner`, `gnome-calendar/weather/clocks`, `deja-dup` | Your decision: keep |
| `bootc` | What manages the immutable image/ISO |
| `kernel-modules-extra` | Brings modules like your Ideapad's (`ideapad_laptop`) |
| `NetworkManager`, `ModemManager`, `fwupd` | Network, modem and firmware |
| `pipewire`, `wireplumber`, `alsa-utils` | System audio |
| `xdg-desktop-portal` / `-gnome` | Without it, flatpak doesn't open camera/files properly |
| `selinux-policy-targeted`, `cups-filters` | Base security and printing |
| `adwaita-icon-theme`, `adw-gtk3-theme` | GNOME theme/icons |
