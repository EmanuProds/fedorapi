#!/usr/bin/env bash
# mise na ISO: o ~/.bashrc do usuario faz `mise activate bash`
# (ver Dotfiles/home/.bashrc) e o pacote mise dos repos vem do
# Terra. Para nao depender do repo no build, instalamos o binario
# oficial via instalador do mise.run com HOME temporario e copiamos
# para /usr/local/bin (PATH padrao de todo login).

set -uo pipefail

echo "=== fedorapi mise ==="

if command -v mise >/dev/null 2>&1; then
  echo "mise ja presente: $(mise --version 2>/dev/null | head -1)"
  exit 0
fi

TMP_HOME="$(mktemp -d)"
if HOME="$TMP_HOME" curl -fsSL https://mise.run | HOME="$TMP_HOME" sh >/dev/null 2>&1 \
   && [ -x "$TMP_HOME/.local/bin/mise" ]; then
  install -m 755 "$TMP_HOME/.local/bin/mise" /usr/local/bin/mise
  echo "mise instalado: $(/usr/local/bin/mise --version 2>/dev/null | head -1)"
else
  echo "WARN: instalacao do mise falhou — ISO sai sem ele;" >&2
  echo "WARN: o ~/.bashrc tolera ausencia? confira antes de cobrar suporte." >&2
fi
rm -rf "$TMP_HOME"
