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

# --- Marcar como concluído ---
touch /var/lib/fedorapi-firstboot.done

echo "fedorapi first boot concluído"