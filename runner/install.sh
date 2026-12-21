#!/usr/bin/env bash
# Instala (uma vez, com senha) os artefatos do runner local da fedorapi:
# wrapper privilegiado do pipeline de ISO + entrada sudoers mínima.
# Rode da raiz do repo:  bash runner/install.sh
#
# O que instala:
#   /usr/local/libexec/fedorapi-iso-priv.sh        (wrapper, 0755 root)
#   /usr/local/libexec/fedorapi-titanoboa-build_iso.sh (vendored, 0440 root)
#   /etc/sudoers.d/fedorapi-iso                    (1 linha, 0440 root)
#
# Para DESINSTALAR:
#   sudo rm /usr/local/libexec/fedorapi-iso-priv.sh \
#           /usr/local/libexec/fedorapi-titanoboa-build_iso.sh \
#           /etc/sudoers.d/fedorapi-iso

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

sudo install -D -m 0755 -o root -g root \
  "$REPO_ROOT/runner/fedorapi-iso-priv.sh" \
  /usr/local/libexec/fedorapi-iso-priv.sh

sudo install -D -m 0440 -o root -g root \
  "$REPO_ROOT/runner/titanoboa-build_iso.sh" \
  /usr/local/libexec/fedorapi-titanoboa-build_iso.sh

sudo install -D -m 0440 -o root -g root \
  "$REPO_ROOT/runner/fedorapi-iso.sudoers" \
  /etc/sudoers.d/fedorapi-iso

# Valida a sintaxe do sudoers (falha aqui = nada foi liberado de facto,
# mas o arquivo já está instalado; visudo -c avisa).
sudo visudo -c

echo
echo "== instalado. Teste (não pede senha): =="
sudo -n /usr/local/libexec/fedorapi-iso-priv.sh status