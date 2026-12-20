#!/usr/bin/env bash
# Módulo BlueBuild customizado para personalizações específicas
# Executado durante o build da imagem

set -euo pipefail

echo "=== módulo customization ==="

# Plymouth: instalar tema se os arquivos existirem
if [ -d /usr/share/plymouth/themes/fedorapi ]; then
  echo "Tema Plymouth fedorapi encontrado"
  plymouth-set-default-theme fedorapi 2>/dev/null || true
fi

# Kernel cmdline: garantir que o arquivo do Ideapad exista
mkdir -p /etc/kernel/cmdline.d
if [ ! -f /etc/kernel/cmdline.d/10-ideapad.conf ]; then
  cat > /etc/kernel/cmdline.d/10-ideapad.conf << 'EOF'
ideapad_laptop.allow_v4_dytc=Y
msft0001:wakeup=disable
intel_iommu=on
iommu.passthrough=0
lockdown=integrity
sysctl.kernel.kexec_load_disabled=1
EOF
  echo "Kernel cmdline do Ideapad criado"
fi

# dconf: atualizar banco de dados
if [ -d /etc/dconf/db/local.d ]; then
  dconf update 2>/dev/null || true
  echo "dconf atualizado"
fi

echo "módulo customization concluído"