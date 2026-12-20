#!/usr/bin/env bash
# Titlebar patch do OpenCode Desktop, aplicado em TEMPO DE BUILD.
#
# Por que no build: na ISO imutavel nao existe patch em runtime
# (o /usr/lib/opencode-desktop/app.asar e somente-leitura e update
# so chega como imagem nova). A fonte Go vendorizada fica em
# /usr/lib/fedorapi/titlebar (copia de
# opencode-hardness/patch/titlebar — manter em sincronia ao
# atualizar la) e e compilada aqui com o golang ja instalado
# pelas camadas anteriores do build.
#
# FAIL-SOFT de proposito: se um update do OpenCode mudar a UI e
# uma ancora do patch sumir, o binario aborta SEM tocar no asar
# e este script apenas avisa e segue — a ISO sai com o Desktop
# funcionando (so sem o ajuste de titlebar) em vez de quebrar
# o build. Correcao = commit no repo do patch; o proximo build
# (CI semanal ou local) ja sai corrigido.

set -uo pipefail

SRC_DIR="/usr/lib/fedorapi/titlebar"

echo "=== fedorapi OpenCode Desktop titlebar patch (build) ==="

# So roda se o Desktop (RPM do 08-opencode.sh) estiver presente.
ASAR_FOUND=""
for cand in /usr/lib/opencode-desktop/app.asar \
            /usr/lib/opencode-desktop/resources/app.asar \
            /opt/opencode-desktop/app.asar; do
  [ -f "$cand" ] && ASAR_FOUND="$cand" && break
done
if [ -z "$ASAR_FOUND" ]; then
  echo "WARN: app.asar do Desktop nao encontrado — pulando patch" >&2
  exit 0
fi
if ! command -v go >/dev/null 2>&1; then
  echo "WARN: go nao encontrado no build — pulando patch" >&2
  exit 0
fi
if [ ! -f "$SRC_DIR/main.go" ]; then
  echo "WARN: fonte Go do patch ausente em $SRC_DIR — pulando" >&2
  exit 0
fi

TMP_BIN="$(mktemp)"
export GOCACHE="$(mktemp -d)"
export GOPROXY=off
export GOFLAGS=-mod=mod

if ! (cd "$SRC_DIR" && go build -o "$TMP_BIN" .); then
  echo "WARN: go build do patch falhou — pulando (ISO sem patch)" >&2
  exit 0
fi

if OPENCODE_PATCH_HOME=/tmp/titlebar-state "$TMP_BIN"; then
  echo "titlebar patch aplicado no build"
else
  echo "WARN: patch nao aplicado (bundle mudou?) — ISO segue sem ele" >&2
fi
rm -f "$TMP_BIN"
exit 0
