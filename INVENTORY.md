# FedoraPI — complete inventory of changes applied to the Bluefin/Bazzite base

This document is the single source of truth for everything FedoraPI changes on top of
the Bluefin Classic (Fedora 45) base image. It is the checklist used to mirror those
changes into the Chairlift (Control Center) catalog, presets and post-install flow.

Scope markers: **[ISO]** = immutable image build, **[MUT]** = `install.sh` mutable
system, **[LEAN]** = lean edition only, **[FULL]** = full/custom edition only.

---

## 1. Identity / rebrand (Bluefin → FedoraPI)

- `os-release`: `NAME=FedoraPI`, `ID=fedorapi`, `ID_LIKE=fedora`, `VERSION_ID=45`,
  `IMAGE_VERSION=45-YYYYMMDDHHMM` (consumed by Chairlift as the Build Version).
- Plymouth theme `fedorapi` (two-step module, no watermark), set as default.
- Wallpaper set (light/dark webp), fastfetch logo, `fedorapi.png` pixmaps.
- OpenCode: custom SVG icon; `opencode-desktop.desktop` removed (single entry).
- Chairlift: icon `ublue-docs`; "Bluefin" → "FedoraPI" in `.desktop` and polkit.
- MOTD template: "Welcome to FedoraPI", glyph stripped, links point to the fedorapi repo.
- dconf wallpaper entries, fastfetch config, profile.d alias removed.
- `image-info.json`: image-name=fedorapi, image-vendor=emanuprods,
  image-ref=ghcr.io/emanuprods/fedorapi.

## 2. Kernel

- **[ISO][FULL]** OGC kernel (Open Gaming Collective, signed by Universal Blue)
  replaces the stock Bluefin kernel — `04-ogc-kernel.sh`: pulls
  `ublue-os/akmods:ogc-45-x86_64` + `akmods-extra`, removes stock kernel,
  installs kernel + xone kmod + ryzen_smu (when the version matches), generates
  initramfs, cleans `/boot`.
- Kernel cmdline (`/etc/kernel/cmdline.d/10-ideapad.conf`): `ideapad_laptop.allow_v4_dytc=Y`,
  `msft0001:wakeup=disable`, `intel_iommu=on`, `iommu.passthrough=0`,
  `lockdown=integrity`, `sysctl.kernel.kexec_load_disabled=1`, `suspend_latency_idle=1`,
  `split_lock_detect=off`, `iommu=force`, `amd_iommu=on`, `module.sig_enforce=1`,
  `lsm=lockdown,yama,integrity,selinux,bpf,landlock,ima`, `quiet rhgb splash loglevel=3`.
- Secure Boot: enroll the Universal Blue key (`ujust enroll-secure-boot-key`).
- **[ISO][LEAN]** keeps the stock Bluefin kernel (no OGC).

## 3. Repositories (DNF)

**ISO (packages.yml):** RPM Fusion (nonfree) via module; COPRs scottames/ghostty,
pgdev/zed, atim/starship, shadowblip/InputPlumber, jackgreiner/lsfg-vk-git,
shdwchn10/ryzenadj, lizardbyte/stable, rivenirvana/morewaita-icon-theme,
atim/lazydocker, atim/resources; Docker CE, Terra, Google Chrome, Tailscale
(vendored repo files under `files/dnf/`).

**Keys imported:** terra, every COPR, Google, Tailscale, Docker.

**[MUT] (install.sh phase 01):** Terra, RPM Fusion free+nonfree, Google Chrome,
COPRs (sneexy/zen-browser, rivenirvana/morewaita-icon-theme, chronoscrat/starship,
atim/resources, atim/lazydocker), Docker CE, Tailscale. dnf tuning:
`max_parallel_downloads=15`, `fastestmirror=True`.

**Build-time cleanup (02-removals.sh):** COPR repo files removed; Docker/RPM Fusion/Terra
stay in the final image.

## 4. RPM packages

**[ISO][FULL] (packages.yml)** — groups:
- Terminal/editors: ghostty, zed, btop (hidden).
- Browsers: google-chrome-stable.
- Essentials: gnome-system-monitor (hidden), papers, plymouth-plugin-two-step,
  plymouth-theme-spinner.
- Dev: git, gh, golang, uv, dnf-plugins-core, podman-compose, lazydocker,
  android-tools, oci-cli, ty, rust-analyzer, rustup, openssl3-libs, gcc,
  pkgconf-pkg-config, alsa-lib-devel, systemd-devel, gopls.
- Gaming base: steam, steam-devices, fdk-aac-free, gamescope, mangohud.
- Gaming (Bazzite): umu-launcher, vkBasalt, vulkan-tools, lsfg-vk, inputplumber,
  ryzenadj, bees, duperemove.
- Wine: wine-core, wine-desktop, wine-mono, winetricks.
- Multimedia: gimp, inkscape, decibels, kooha.
- System: earlyoom, sbsigntools, grubby, hunspell-pt-BR, tesseract,
  tesseract-langpack-por, inotify-tools, icoutils.
- Files: file-roller, 7zip-standalone, unrar, cabextract.
- GNOME apps: baobab, gnome-calendar, gnome-weather, gnome-clocks, loupe,
  showtime, gnome-calculator, gnome-text-editor, simple-scan, snapshot.
- Interface/themes: starship, morewaita-icon-theme, adw-gtk3-theme, resources.
- Printing: cups-pdf. Network: tailscale. Streaming: Sunshine.
- GNOME integration: grilo-plugins, gnome-shell-extension-gsconnect.
- Virtualization: virt-manager, libvirt, qemu-kvm.
- Docker: docker-ce, docker-ce-cli, containerd.io, docker-buildx-plugin,
  docker-compose-plugin.

Removed (packages.yml `remove`): fish, zsh, htop, vim, borgbackup.
Excluded: ghostty split packages, akmod-ryzen_smu.

**[ISO][LEAN] (packages-lean.yml):** minimal base + shell only (no games/dev/virt).

**[MUT] (lists/packages.txt):** ghostty, zed, topgrade, resources, kooha,
google-chrome-stable, zen-browser, steam, steam-devices, gamemode, gamescope,
mangohud, wine-*, podman, podman-compose, docker-ce*, distrobox, btrfs-progs,
btrfs-assistant, snapper, btrbk, smartmontools, cups, cups-pdf, gutenprint*,
foomatic, samba*, gimp, inkscape, decibels, nautilus-python, grilo-plugins,
gnome-epub-thumbnailer, ffmpegthumbnailer, fastfetch, ddcutil, earlyoom, fuse,
tesseract*, inotify-tools, icoutils, file-roller, 7zip*, unrar, cabextract, zip,
android-tools, jq, wget2-wget, git, golang, uv, morewaita-icon-theme, starship,
adw-gtk3-theme.

## 5. Flatpaks (system scope)

**[ISO][FULL] (flatpaks.yml):** com.microsoft.Edge, io.github.anil_e.Codd,
studio.planetpeanut.Bobby, me.iepure.devtoolbox, es.danirod.Cartero,
io.github.shonebinu.Brief, com.ranfdev.DistroShelf, com.anydesk.Anydesk,
org.remmina.Remmina, com.rustdesk.RustDesk, io.anytype.anytype,
org.gnome.gitlab.somas.Apostrophe, page.codeberg.libre_menu_editor.LibreMenuEditor,
org.kde.drawy, com.calibre_ebook.calibre, io.github.diegoivan.pdf_metadata_editor,
io.gitlab.theevilskeleton.Upscaler, org.pitivi.Pitivi,
io.gitlab.adhami3310.Impression, net.retrodeck.retrodeck,
org.prismlauncher.PrismLauncher, com.vysp3r.ProtonPlus,
com.github.Matoking.protontricks, io.github.radiolamp.mangojuice,
com.steamgriddb.SGDBoop, io.github.flattool.Warehouse, it.mijorus.gearlever,
com.github.tchx84.Flatseal, com.mattjakeman.ExtensionManager,
io.github.flattool.Ignition, io.github.realmazharhussain.GdmSettings,
io.github.giantpinkrobots.varia, org.nickvision.tubeconverter,
org.freedesktop.Platform.ffmpeg-full/x86_64/24.08, org.gtk.Gtk3theme.adw-gtk3,
org.gtk.Gtk3theme.adw-gtk3-dark.

**[ISO][LEAN]:** org.mozilla.firefox + themes/runtimes only.

**[MUT] (lists/flatpak.txt):** same base set as the ISO full list.

## 6. GNOME Shell extensions

**[ISO] (07-extensions.sh / 03-lean-extensions.sh):** adw-gtk3-colorizer,
Bluetooth-Battery-Meter, caffeine, center-window, gtk3-auto-dark,
hide-universal-access, hotedge, just-perfection-desktop, legacyschemeautoswitcher,
rounded-window-corners, shotzy, system-monitor, tasks-in-panel, touchpad, dhruva,
gradia-integration, soft-brightness-plus, tailscale-gnome-qs.

**[MUT] (lists/extensions.txt):** same set + gsconnect@andyholmes.github.io.

## 7. Build scripts (iso/files/scripts)

01-customization.sh — Plymouth fedorapi theme, Ideapad cmdline, dconf, Papers/Ghostty default.
02-removals.sh — conditional bloatware removal + COPR cleanup.
02-lean-removals.sh — lean-only removals + desktop-entry pruning.
03-epic.sh — Epic Games Launcher AppImage → ~/.appimages + icon.
03-lean-extensions.sh — GNOME extensions (lean).
04-ogc-kernel.sh — OGC kernel + xone + ryzen_smu.
05-bun.sh — Bun official binary + node/npm/npx shims.
05-lean-fonts.sh — JetBrainsMono Nerd (lean).
06-mise.sh — mise official → /usr/bin.
07-extensions.sh — GNOME extensions (full).
08-opencode.sh — OpenCode CLI + Desktop RPM.
09-freellmapi.sh — FreeLLMAPI RPM.
10-titlebar.sh — OpenCode Desktop titlebar patch (Go).
11-gtk-theme-sync.sh — gtk-theme-sync daemon (Go).
12-usage.sh — usage (jdx) binary.
13-adwaita-colors.sh — Adwaita-Colors + MoreWaita.
14-markdown-oxide.sh — markdown-oxide (cargo).
15-mesa-freeworld.sh — mesa freeworld (H.264/HEVC).
16-fonts.sh — JetBrainsMono Nerd (full).
17-bun-lsps.sh — LSPs via bun (bash/html/css/json/eslint/tailwind/vtsls/gh-actions/yaml).
18-rebrand.sh — full rebrand + /etc/chairlift/config.yml + motd + icon cache.
19-opt-relocate.sh — /opt → /usr/lib (Chrome, FreeLLMAPI, Epic) + icons.
20-linuxtoys.sh — LinuxToys RPM.
21-chairlift.sh — Chairlift from source (tag v26.12.11) + patches + wordmarks.
22-sunshine-kms.sh — Sunshine KMS (setcap + capture=kms).
23-graphify.sh — Graphify CLI (uv tool, Python 3.14).
24-sqls.sh — sqls SQL LSP (go install).
fedorapi-firstboot.sh — first-boot service.

## 8. systemd (ISO)

**[FULL] enabled:** tailscaled, docker, docker.socket, containerd, libvirtd,
inputplumber, input-remapper, fedorapi-firstboot, systemd-resolved,
fedorapi-flatpaks, uupd.timer, ublue-booted-image.
**Masked:** firewalld, system-flatpak-setup.timer.

**[LEAN] enabled:** fedorapi-firstboot, systemd-resolved, fedorapi-flatpaks,
uupd.timer, ublue-booted-image. Masked: firewalld, system-flatpak-setup.timer.

Custom units: fedorapi-firstboot.service, fedorapi-flatpaks.service,
ublue-booted-image.service, gtk-theme-sync.service (user),
fedorapi-games-folder.service (skel), freellmapi-silent.service (skel).

**[MUT] (lists/services.txt):** docker.service, docker.socket, cups.service,
fstrim.timer, earlyoom.service, tailscaled.service.

## 9. Configuration / dconf / skel

- `/etc/dconf/db/local.d/00-user-overrides.db` (GDM overrides).
- skel `.config`: ghostty, zed, topgrade, mimeapps, autostart, systemd user,
  inkscape, photogimp, fastfetch, gtk-3.0, environment.d (go), skel/go/env.
- skel `.local/share/applications`: Chrome PWAs, wine, Sunshine, RustDesk, etc.
- skel `.local/share/themes/adw-inkscape`, `.local/share/icons`.
- `/etc/profile.d/10-fedorapi-dev.sh`: GOPATH ~/.go, Bun shims, PATH, completions.
- `/etc/skel/.bashrc`: PATH, starship, aliases.
- `/etc/skel/.config/mimeapps.list`: Chrome default (full) / Firefox (lean).
- `/etc/kernel/cmdline.d/10-ideapad.conf`, `/etc/default/grub`.
- `/etc/dconf/db/gdm.d/01-fedorapi-gdm`.
- `/etc/sunshine/sunshine.conf` and skel (capture=kms).

## 9b. Sunshine (portal prompt fix)

Root cause: Sunshine reads ~/.config/sunshine/sunshine.conf first; if missing, falls back to the Wayland portal (permission prompt).
Fix: create ~/.config/sunshine/sunshine.conf with `capture = kms` (applied on host; skel + app-manager updated for image).
app-manager sunshine entry now seeds the invoking user's ~/.config/sunshine via PKEXEC_UID.

## 10. Chairlift (Control Center) — patches 0013–0016

Patches added in this session:
- 0013: curated apps (all app-manager IDs) + build-tools in dev catalog.
- 0014: markdown-oxide (dev catalog + app-manager cargo helper).
- 0015: gaming flatpaks (protontricks, mangojuice, SGDBoop).
- 0016: tweaks tuning (BBR, split-lock via pkexec fedorapi-tune).

## 10. Chairlift (Control Center)

**Patches (0001–0012):** develop-stream labels; hide changelog; Developer page
(Source Rpm, Zed/OpenCode RPM + VSCode/VSCodium brew, no WSL, Docker via RPM);
Recovery (Powerwash → Recovery); Tweaks + Gaming pages (toggle-user-motd + weekday
gsettings; Gaming catalog Steam/Heroic/Lutris/ProtonPlus); Build version hide
details; Development curated pages; Bun runtime; Graphify CLI; Python SQL LSP;
jdtls option; Rust toolchain.

**Config `/etc/chairlift/config.yml`:** maintenance (edition switch, freespace),
development_apps, features (gaming off, dx off, printers on, compass on,
desktop_integrations on, bluefin_cli on), tweaks, gaming (conditional on steam),
agents off, livery off, applications (curated_apps on, brew_bundles off →
bundles_paths /usr/share/fedorapi/homebrew), help (fedorapi URLs).

**Presets (Maintenance page, pkexec):** essential/developer/gaming/full
(.rpms/.flatpaks).

**App manager (polkit, allowlist by catalog ID):** chrome, firefox, edge, rustdesk,
resources, btop, varia, gearlever, zed, opencode, docker, git, github-cli, go, bun,
graphify, sqls, jdtls, gopls, uv, build-tools, android-tools, ty, rust-analyzer,
rustup, oci-cli, podman-compose, lazydocker, steam, retrodeck, prismlauncher,
sunshine, input-remapper.

**Edition switch:** /usr/libexec/fedorapi-edition-standard, fedorapi-edition-custom.

**Homebrew bundle:** fedorapi-dev.Brewfile (llmman tap).

**Channels:** channels.yml (fedorapi + fedorapi-slim: stable/latest/45 ↔ develop).
ublue-booted-image.service writes /run/ublue-os/booted-image.

## 11. External apps / binaries (non-RPM)

OpenCode CLI (tar.gz → /usr/bin/opencode) + Desktop (RPM); FreeLLMAPI (RPM →
/usr/lib/FreeLLMAPI); Epic Games Launcher (AppImage → /usr/lib/fedorapi);
LinuxToys (RPM); Google Chrome (RPM → /usr/lib/google/chrome); Sunshine (COPR
lizardbyte); Graphify (uv tool, Python 3.14); sqls (go install); ty (Fedora RPM);
jdtls (Eclipse, via app-manager); Bun (official binary); mise (official installer);
usage (jdx); markdown-oxide (cargo); gtk-theme-sync (Go, vendored); titlebar patch
(Go, vendored); retrodeck/prism/protonplus/SGDBoop (flatpaks).

## 12. LSPs / tooling

- Bun (17-bun-lsps.sh): bash-language-server, vscode-langservers-extracted,
  @tailwindcss/language-server, @vtsls/language-server, gh-actions-language-server,
  yaml-language-server.
- Fedora RPM: gopls, ty, rust-analyzer. Go: sqls, gopls. Cargo: markdown-oxide (now also in Chairlift dev catalog + app-manager, patch 0014).
- uv: graphifyy[mcp], ruff, basedpyright, ty (mutable).
- [MUT] npm globals: @opencode/cli, prettier.

## 13. Tuning

- split_lock_detect=off, lockdown=integrity, suspend_latency_idle=1, amd_iommu=on
  (grubby).
- sysctl: BBR + fq qdisc + MTU probing (90-fedorapi-tuning.conf).
- vm.min_free_kbytes = 1% RAM (service).
- MESA_SHADER_CACHE_MAX_SIZE=12G, AMD_VULKAN_ICD=RADV (/etc/environment).
- WiFi Realtek 8822CE (rtw88_8822ce).
- Snapper: NUMBER_LIMIT=5, timeline off, cleanup yes.
- dnf5 snapshot hook (pre/post transaction).
- grub-btrfs + snapshots submenu, menu_auto_hide=1.
- Secure Boot keys (sbctl) + boot-chain signing.
- fwupd HSI check.
- Snapper baseline snapshot.

## 14. Codecs / video

- ffmpeg (swap ffmpeg-free → ffmpeg).
- mesa-va-drivers-freeworld, mesa-vulkan-drivers-freeworld.
- multimedia group (dnf).
- libva-utils, svt-av1-libs.
- mesa freeworld (H.264/HEVC) — clean swap or forced install.

## 15. Virtualization

- virt-manager, libvirt, qemu-kvm, virt-install.
- user in libvirt group.
- firewalld masquerade on libvirt zone.
- iptables DOCKER-USER/FORWARD rules for virbr0.
- libvirt-vm-forward.service (persistent).
- libvirt default network DNS forwarders 8.8.8.8/1.1.1.1.
- **[ISO][FULL]** `fedorapi-libvirt-forward.service` +
  `/usr/libexec/fedorapi-libvirt-forward`: nftables `DOCKER-USER` rules
  (`iifname "virbr0" accept`, `oifname "virbr0" ct state established,related accept`)
  so Docker's `ip filter FORWARD` policy drop does not block libvirt NAT
  (firewalld is masked in the image; without this, VM outbound TCP stays in
  SYN_SENT).

## 16. GDM / GNOME

- GDM dconf profile (system-db:gdm).
- text-scaling-factor=1.25 (99-gdm-scale overrides 95-gdm-settings).
- monitors.xml → seat0/config + legacy + /etc/xdg.
- GdmSettings extension sync.
- PhotoGIMP (payload 3.0 → detected config folder).
- Inkscape adw-inkscape theme.

## 17. Git

- user.name/user.email global.
- SSH key (id_ed25519) added to agent + GitHub test.
- credential.helper=store (optional).

---

## Notes for mirroring into Chairlift

Chairlift already consumes: config.yml, presets (essential/developer/gaming/full),
app-manager allowlist, patches 0001–0012, bundles_paths, channels.yml.

Still to mirror: every item in sections 2–17 that is not yet a Chairlift catalog
entry, tweak, or preset line — in particular the curated-apps list (section 11),
the LSP/tooling set (section 12), the tuning set (section 13) and the virtualization
set (section 15).
