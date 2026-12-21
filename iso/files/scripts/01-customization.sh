#!/usr/bin/env bash
# Script de customização executado durante o build da imagem
# Configura Plymouth, GDM, dconf, kernel cmdline e outras personalizações

set -euo pipefail

echo "=== fedorapi customização ==="

# --- Preparação de base ---
# NOTA (21/12/2026): binários de build NÃO vão para /usr/local — o
# buildah descarta /usr/local (e /var) ao commitar imagem ostree, então
# tudo que ia para lá sumia da imagem final (bun/mise/usage/etc. faltavam
# no sistema instalado). Alvos corretos: /usr/bin (scripts 05/06/08/11/
# 12/14/17) e /usr/share/fonts (16).
mkdir -p /usr/share/fonts

# --- Plymouth: tema fedorapi (two-step = réplica do spinner da Fedora) ---
# O tema fedorapi (fedorapi.plymouth, módulo two-step) replica o spinner
# stock da máquina do usuário: spinner centralizado (.5/.5) + wordmark
# Fedora como watermark (centro horizontal, 96% vertical — a mesma posição
# que o spinner stock configura). O two-step carrega o watermark do
# arquivo FIXO 'watermark.png' dentro do ImageDir (strings do two-step.so:
# "%s/watermark.png") — por isso copiamos fedora-gdm-logo.png (o mesmo do
# GDM, já em /usr/share/pixmaps via módulo files) com esse nome. Os frames
# de animação (animation-*/throbber-*) e os assets de tela de bloqueio são
# copiados do tema spinner stock instalado (plymouth-theme-spinner em
# packages.yml): ativos casam com a versão do plymouth da imagem e o repo
# não carrega PNGs (~370KB no total).
FEDORAPI_PLYMOUTH_DIR=/usr/share/plymouth/themes/fedorapi
STOCK_SPINNER_DIR=/usr/share/plymouth/themes/spinner
if [ -d "$STOCK_SPINNER_DIR" ]; then
  mkdir -p "$FEDORAPI_PLYMOUTH_DIR"
  cp -a "$STOCK_SPINNER_DIR"/*.png "$FEDORAPI_PLYMOUTH_DIR/" 2>/dev/null || true
else
  echo "WARN: tema spinner stock ausente — Plymouth fedorapi sem animação" >&2
fi
if [ -f /usr/share/pixmaps/fedora-gdm-logo.png ]; then
  cp /usr/share/pixmaps/fedora-gdm-logo.png "$FEDORAPI_PLYMOUTH_DIR/watermark.png"
else
  echo "WARN: fedora-gdm-logo.png ausente — Plymouth sem watermark" >&2
fi
if [ -d "$FEDORAPI_PLYMOUTH_DIR" ]; then
  echo "Definindo tema Plymouth fedorapi..."
  plymouth-set-default-theme fedorapi || true
fi

# --- Kernel cmdline: parâmetros para Lenovo Ideapad 3 15ALC6 ---
# Criar arquivo de configuração do kernel cmdline
mkdir -p /etc/kernel/cmdline.d
# Mantém em sincronia com files/etc/kernel/cmdline.d/10-ideapad.conf
# (o módulo files já copia o arquivo; este reescrita garante o conteúdo
#  mesmo que a ordem de módulos mude). Params da máquina atual adicionados
#  dez/2026 a pedido do usuário (ver o arquivo do módulo files p/ diffs).
cat > /etc/kernel/cmdline.d/10-ideapad.conf << 'EOF'
# Lenovo Ideapad 3 15ALC6 (Ryzen 5 5500U + Vega 7)
# Habilitar power profiles via DYTC v4
ideapad_laptop.allow_v4_dytc=Y
# Prevenir freeze ao suspender (desabilitar wakeup do touchpad MSFT)
msft0001:wakeup=disable
# Fortnite / EAC v2: exigido MESMO em AMD (guia oficial Epic/EAC).
# intel_iommu=on nao configura o IOMMU AMD — o EAC apenas exige a
# flag presente. Manter IOMMU (AMD-Vi) ligado na BIOS.
intel_iommu=on
iommu.passthrough=0
lockdown=integrity
sysctl.kernel.kexec_load_disabled=1
# --- params da máquina atual (adicionados dez/2026 a pedido do usuário) ---
suspend_latency_idle=1
split_lock_detect=off
iommu=force
amd_iommu=on
module.sig_enforce=1
lsm=lockdown,yama,integrity,selinux,bpf,landlock,ima
# Plymouth: sem rhgb/splash o dracut NÃO ativa o splash no boot
# (confirmado no smoke test 21/12/2026 — boot instalado subia em texto).
quiet rhgb splash
EOF

echo "Kernel cmdline configurado para Ideapad 3 15ALC6"

# --- dconf: configurações do GNOME ---
# Aplicar overrides de dconf
if [ -d /etc/dconf/db/local.d ]; then
  echo "Aplicando configurações dconf..."
  dconf update || true
fi

# --- GDM: escala de interface ---
# Configurar escala 125% no login screen (se necessário)
# Isso seria feito via dconf ou arquivo de configuração específico

# --- Aplicativos padrão ---
# Papers como viewer de PDF padrão (evince foi removido)
if [ -f /usr/share/applications/org.gnome.Papers.desktop ]; then
  echo "Definindo Papers como padrão para PDF..."
  xdg-mime default org.gnome.Papers.desktop application/pdf 2>/dev/null || true
fi

# Ghostty como terminal padrão (gnome-terminal foi removido)
# Garante alternativa e entrada no portal de terminal do sistema
if command -v ghostty >/dev/null 2>&1; then
  echo "Ghostty presente como terminal padrão"
  update-alternatives --set gnome-terminal /usr/bin/ghostty 2>/dev/null || true
fi

# Apps mantidos mas OCULTOS do menu (NoDisplay=true nos .desktop em
# files/usr/share/applications/): gnome-system-monitor, btop, nano.
# Eles continuam instalados e funcionam pelo terminal/extensões.

echo "Customização concluída"