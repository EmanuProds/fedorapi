#!/usr/bin/env bash
# markdown-oxide (LSP de Markdown p/ PKM/Obsidian) na ISO: instalado via
# cargo a partir do repo oficial (Feel-ix-343/markdown-oxide). NÃO há
# pacote no repo do Fedora nem no crates.io — o caminho "via cargo" é
# `cargo install --locked --git` (toolchain cargo/rust do repo do Fedora,
# seguindo a regra do usuário: LSPs via repo/COPR, nada via mise).
#
# A toolchain rust é removida depois: só o binário fica na imagem (o
# stack de dev da ISO é Go/Python/JS; quem precisar de rust de novo é
# `dnf install cargo rust`).
#
# FAIL-SOFT: LSP opcional — falha aqui não derruba o build.

set -uo pipefail

REPO_GIT="https://github.com/Feel-ix-343/markdown-oxide.git"
echo "=== fedorapi markdown-oxide (via cargo) ==="

if ! dnf -y install cargo rust >/dev/null 2>&1; then
  echo "WARN: instalação do cargo/rust falhou — markdown-oxide pulado" >&2
  exit 0
fi

CARGO_TMP="$(mktemp -d)"
export CARGO_HOME="$CARGO_TMP/cargo"
export CARGO_TERM_COLOR=never

if cargo install --locked --git "$REPO_GIT" markdown-oxide >/dev/null 2>&1; then
  BIN="$CARGO_HOME/bin/markdown-oxide"
  if [ -x "$BIN" ]; then
    install -m 755 "$BIN" /usr/local/bin/markdown-oxide
    echo "markdown-oxide instalado: $(/usr/local/bin/markdown-oxide --version 2>/dev/null || echo '?')"
  else
    echo "WARN: binário markdown-oxide não encontrado após o cargo install" >&2
  fi
else
  echo "WARN: cargo install do markdown-oxide falhou — pulado (toolchain removida mesmo assim)" >&2
fi

# remove a toolchain (o binário instalado não depende dela)
dnf -y remove cargo rust >/dev/null 2>&1 || true
rm -rf "$CARGO_TMP"
exit 0