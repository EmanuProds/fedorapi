#!/usr/bin/env bash
# Script executado no primeiro boot após instalação
# Configurações que não podem ser feitas durante o build

set -euo pipefail

echo "=== fedorapi first boot ==="

# --- Aplicar kernel cmdline ---
# Regenerar initramfs com as novas configurações
dracut --regenerate-all --force || true

# --- Aplicar dconf ---
dconf update || true

# --- Secure Boot: preparar a matrícula da chave Universal Blue (MOK) ---
# O instalador da ISO (isogenerator) já tenta o estágio automático, e em
# boot via Ventoy o passo pode não ter acontecido. Aqui o pedido fica
# pronto para a tela azul MokManager do próximo reboot — vale para o
# kernel OGC E para os kmods (xone/ryzen_smu), todos assinados pela
# mesma chave. A confirmação final (senha pública "universalblue") é
# sempre manual: exigência do firmware, não dá para automatizar.
if [ -x /usr/bin/mokutil ] && [ -f /etc/pki/akmods/certs/akmods-ublue.der ]; then
  if mokutil --sb-state 2>/dev/null | grep -q "SecureBoot enabled"; then
    if printf 'universalblue\nuniversalblue\n' | \
       mokutil --import /etc/pki/akmods/certs/akmods-ublue.der; then
      echo "Secure Boot: chave Universal Blue preparada — na tela azul do"
      echo "próximo reboot: Enroll MOK >password universalblue"
    else
      echo "WARN: mokutil --import falhou (MOK não preparada)" >&2
    fi
  fi
fi

# --- Marcar como concluído ---
touch /var/lib/fedorapi-firstboot.done

echo "fedorapi first boot concluído"