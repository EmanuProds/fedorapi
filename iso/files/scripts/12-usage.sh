#!/usr/bin/env bash
# usage (jdx/usage — o mesmo autor do mise) na ISO: binário oficial das
# releases do GitHub. NÃO há pacote 'usage' nos repos do Fedora (nem no
# COPR conhecido) e o usuário vetou instalação via mise — então o caminho
# é o binário oficial da release, no padrão dos scripts 03/05/09.
#
# A URL do asset muda a cada release (nome versionado), então é resolvida
# em tempo de build. FONTE PRIMÁRIA: /etc/fedorapi/releases.env, gravado
# pelo workflow (step "Resolver releases") com github.token AUTENTICADO —
# a API sem auth do GitHub rate-limita (403) o IP compartilhado dos
# runners e era a causa da falha silenciosa deste asset (builds de
# 20/12/2026). A API vira fallback apenas p/ build local fora do workflow.
#
# O tarball traz `usage` + a man page; as completions (bash/zsh/fish) são
# assets separados — instalamos a de bash (o shell da ISO).
#
# FAIL-SOFT: ferramenta de conveniência — falha aqui não derruba o build.

set -uo pipefail

REL_ENV="/etc/fedorapi/releases.env"
API_URL="https://api.github.com/repos/jdx/usage/releases/latest"
echo "=== fedorapi usage (binário oficial) ==="

TMP_DIR="$(mktemp -d)"

rel_url() { # rel_url <CHAVE> — valor gravado pelo workflow (sem rate-limit)
  if [ -f "$REL_ENV" ]; then
    sed -n "s/^$1=//p" "$REL_ENV" | head -1
  fi
}

API_JSON=""
api_resolve() { # api_resolve <sufixo-do-nome> — fallback sem auth (pode dar rate-limit)
  if [ -z "$API_JSON" ]; then
    API_JSON="$(curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 "$API_URL" 2>/dev/null || true)"
  fi
  printf '%s' "$API_JSON" | python3 -c 'import json,sys
suffix = sys.argv[1]
try:
    rel = json.load(sys.stdin)
    for a in rel.get("assets", []):
        if a["name"].endswith(suffix):
            print(a["browser_download_url"]); break
except Exception:
    pass' "$1" 2>/dev/null || true
}

TAR_URL="$(rel_url USAGE_TAR_URL)"
[ -n "$TAR_URL" ] || TAR_URL="$(api_resolve "x86_64-unknown-linux-gnu.tar.gz")"
if [ -z "$TAR_URL" ]; then
  echo "WARN: não achei o asset linux x86_64 do usage (releases.env nem API)" >&2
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
  COMP_URL="$(rel_url USAGE_BASH_COMP_URL)"
  [ -n "$COMP_URL" ] || COMP_URL="$(api_resolve "usage.bash")"
  if [ -n "$COMP_URL" ] \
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