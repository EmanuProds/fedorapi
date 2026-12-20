#!/usr/bin/env bash
# usage (jdx/usage — o mesmo autor do mise) na ISO: binário oficial das
# releases do GitHub. NÃO há pacote 'usage' nos repos do Fedora (nem no
# COPR conhecido) e o usuário vetou instalação via mise — então o caminho
# é o binário oficial da release, no padrão dos scripts 03/05/09.
#
# O tarball traz `usage` + a man page; as completions (bash/zsh/fish) são
# assets separados — instalamos a de bash (o shell da ISO).
#
# FAIL-SOFT: ferramenta de conveniência — falha aqui não derruba o build.

set -uo pipefail

API_URL="https://api.github.com/repos/jdx/usage/releases/latest"
echo "=== fedorapi usage (binário oficial) ==="

TMP_DIR="$(mktemp -d)"
JSON="$(curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 "$API_URL" 2>/dev/null || true)"
resolve_asset() { # resolve_asset <sufixo-do-nome>
  printf '%s' "$JSON" | python3 -c 'import json,sys
suffix = sys.argv[1]
try:
    rel = json.load(sys.stdin)
    for a in rel.get("assets", []):
        if a["name"].endswith(suffix):
            print(a["browser_download_url"]); break
except Exception:
    pass' "$1" 2>/dev/null || true
}

TAR_URL="$(resolve_asset "x86_64-unknown-linux-gnu.tar.gz")"
if [ -z "${TAR_URL:-}" ]; then
  echo "WARN: não achei o asset linux x86_64 na última release do usage" >&2
  rm -rf "$TMP_DIR"
  exit 0
fi

if curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
      -o "$TMP_DIR/usage.tar.gz" "$TAR_URL" \
   && tar -xzf "$TMP_DIR/usage.tar.gz" -C "$TMP_DIR" usage usage.1 2>/dev/null \
   && [ -f "$TMP_DIR/usage" ]; then
  install -m 755 "$TMP_DIR/usage" /usr/local/bin/usage
  [ -f "$TMP_DIR/usage.1" ] && install -m 644 -D "$TMP_DIR/usage.1" \
    /usr/local/share/man/man1/usage.1
  # completion de bash (asset separado; opcional)
  COMP_URL="$(resolve_asset "usage.bash")"
  if [ -n "${COMP_URL:-}" ] \
     && curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
          -o "$TMP_DIR/usage.bash" "$COMP_URL"; then
    install -m 644 -D "$TMP_DIR/usage.bash" \
      /usr/share/bash-completion/completions/usage
  fi
  echo "usage instalado: $(/usr/local/bin/usage --version 2>/dev/null || echo '?')"
else
  echo "WARN: instalação do usage falhou — ver log do build" >&2
fi
rm -rf "$TMP_DIR"
exit 0