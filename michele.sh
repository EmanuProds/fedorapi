#!/usr/bin/env bash
# michele.sh — lean: light dev profile, VS Code (instead of Zed), no snapper/virtualization.
# Reuses fedorapi's lib/; select the phases below.

set -euo pipefail
IFS=$'\n\t'

export MICHELE=1

source "$(dirname -- "${BASH_SOURCE[0]}")/lib/common.sh"

# Extra repos: VS Code (Microsoft) — instead of Terra/Zed.
if [ ! -f /etc/yum.repos.d/vscode.repo ]; then
  try_warn rpm --import https://packages.microsoft.com/keys/microsoft.asc
  cat > /etc/yum.repos.d/vscode.repo <<'EOF'
[code]
name=Visual Studio Code
baseurl=https://packages.microsoft.com/yumrepos/vscode
enabled=1
gpgcheck=1
gpgkey=https://packages.microsoft.com/keys/microsoft.asc
EOF
  ok "vscode repo added"
fi

PHASES=(
  "01:Third-party repos (Terra, RPM Fusion, COPRs, Docker CE)"
  "02:Removal of pre-installed bloatware"
  "03:Bun + Python/uv (toolchains)"  "04:dnf packages + opencode/omniroute/sunshine/runtime"
  "05:Codecs and video acceleration (Radeon)"
  "07:systemd services + tailscale"
  "08:Flathub + flatpaks"
  "09:Dotfiles (clone)"
  "10:GNOME (dconf)"
  "11:GNOME extensions"
  "12:Customization (OpenCode + helpers + Plymouth + fonts)"
  "15:GDM (login screen: 125% interface scaling)"
  "16:Git (identity, SSH key and HTTPS credentials)"
)

step "Starting Michele Fedora $FDC post-install (logs at: $LOG)"

for entry in "${PHASES[@]}"; do
  num="${entry%%:*}"
  desc="${entry#*:}"
  if ask_phase "$num" "$desc"; then
    source "$SCRIPT_DIR/lib/phases/$num.sh" || warn "phase $num had errors (continuing)"
  else
    ok "Skipped by user"
  fi
done

# gtk-theme-sync + titlebar (clone + install), in case phase 12 was skipped.
step "gtk-theme-sync + titlebar"
if [ ! -x "$SUH/.local/bin/gtk-theme-sync" ]; then
  clone_repo "https://github.com/EmanuProds/gtk-theme-sync.git" "$CLONES/gtk-theme-sync" 2>/dev/null || true
  # repo is Go now: compile from source (GOPROXY=off, zero deps)
  if [ -f "$CLONES/gtk-theme-sync/main.go" ] && command -v go >/dev/null 2>&1; then
    if GOPROXY=off GOCACHE=/tmp/gts-gocache go build -C "$CLONES/gtk-theme-sync" -o "$CLONES/gtk-theme-sync-bin" . 2>/dev/null; then
      install -m 755 -o "$SUDO_USER" -g "$(id -gn "$SUDO_USER")" "$CLONES/gtk-theme-sync-bin" "$SUH/.local/bin/gtk-theme-sync"
      install -d -m 755 -o "$SUDO_USER" -g "$(id -gn "$SUDO_USER")" "$SUH/.config/systemd/user"
      [ -f "$CLONES/gtk-theme-sync/units/gtk-theme-sync.service" ] && install -m 644 -o "$SUDO_USER" -g "$(id -gn "$SUDO_USER")" "$CLONES/gtk-theme-sync/units/gtk-theme-sync.service" "$SUH/.config/systemd/user/"
      as_user systemctl --user daemon-reload || true
      try_warn as_user systemctl --user enable --now gtk-theme-sync.service
    else
      warn "gtk-theme-sync Go build failed"
    fi
  fi
fi
if [ ! -x "$SUH/.local/bin/opencode-desktop-titlebar-patch" ]; then
  clone_repo "https://github.com/EmanuProds/opencode-desktop-titlebar.git" "$CLONES/titlebar" 2>/dev/null || true
  if [ -f "$CLONES/titlebar/opencode-desktop-titlebar-patch" ]; then
    install -m 755 -o "$SUDO_USER" -g "$(id -gn "$SUDO_USER")" "$CLONES/titlebar/opencode-desktop-titlebar-patch" "$SUH/.local/bin/opencode-desktop-titlebar-patch"
  fi
fi

# Stock Fedora kernel as default (no tuning/snapper).
step "Kernel Fedora stock (default)"
kdef=$(ls /boot 2>/dev/null | grep 'vmlinuz-.*\.fc[0-9]' | grep -v cachy | sort -V | tail -1 || true)
if [ -n "$kdef" ]; then try_warn grubby --set-default="/boot/$kdef" || true; ok "default kernel: $kdef"; else warn "no Fedora stock kernel in /boot"; fi

step "Cleanup"
opencode_cli_heal
rm -rf "$CLONES" || true
try_warn flatpak uninstall -y --unused --system || true
ok "Done :D — reboot recommended!"
