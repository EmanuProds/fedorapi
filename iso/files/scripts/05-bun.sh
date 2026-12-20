#!/usr/bin/env bash
# Bun na ISO: o Fedora 45 nao tem pacote 'bun' nos repos padrao
# (conferido com dnf list). Baixamos o binario oficial do GitHub
# (oven-sh/bun) em tempo de build e instalamos em /usr/local/bin.
# O PATH/compatibilidade ~/.bun/bin fica em
# files/etc/profile.d/10-fedorapi-dev.sh.
# Atualizacoes do bun vem pelos rebuilds semanais da ISO (o
# `bun upgrade` tentaria gravar em /usr/local, sistema imutavel).

set -uo pipefail

BUN_URL="https://github.com/oven-sh/bun/releases/latest/download/bun-linux-x64.zip"

echo "=== fedorapi Bun (binario oficial) ==="

TMP_DIR="$(mktemp -d)"
if curl -fL --retry 3 --retry-delay 5 --connect-timeout 30 \
     -o "$TMP_DIR/bun.zip" "$BUN_URL"; then
  python3 -m zipfile -e "$TMP_DIR/bun.zip" "$TMP_DIR/extracted"
  SRC="$(find "$TMP_DIR/extracted" -name bun -type f | head -1 || true)"
  if [ -n "${SRC:-}" ] && [ -f "$SRC" ]; then
    install -m 755 "$SRC" /usr/local/bin/bun
    echo "bun instalado: $(/usr/local/bin/bun --version 2>/dev/null || echo '?')"
  else
    echo "WARN: binario bun nao encontrado no zip baixado" >&2
  fi
else
  echo "WARN: download do Bun falhou — ISO sai sem ele;" >&2
  echo "WARN: instale depois com: curl -fsSL https://bun.sh/install | bash" >&2
fi
rm -rf "$TMP_DIR"
