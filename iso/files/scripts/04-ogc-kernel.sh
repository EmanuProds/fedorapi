#!/usr/bin/env bash
# Kernel OGC (Bazzite) — DESATIVADO por padrao (decisao do usuario:
# so ativar se nao atrapalhar desenvolvimento e uso diario).
#
# Avaliacao (REMOVALS.md, secao Kernel OGC): o OGC e o kernel Fedora
# + patches de gaming aprovados em revisao upstream, na mesma major
# do Fedora 45. Dev/dia a dia nao sao afetados por desenho (ferramentas
# rodam em userspace/containers; este hardware nao usa modulo DKMS).
# Caveat: cadencia de update segue os builds OGC/Bazzite e a chave de
# assinatura e a do Universal Blue (matricular via MOK na 1a vez).
#
# Para ativar: crie o arquivo marcador vazio
#   iso/files/scripts/.enable-ogc
# e implemente a troca via stage do Containerfile (metodo oficial do
# akmods: COPY --from=ghcr.io/ublue-os/akmods:<tag-ogc> + dnf remove/
# install do kernel) — ver REMOVALS.md. Este script existe como gate
# e documentacao; enquanto o metodo nao for ligado no build, ele
# apenas avisa e mantem o kernel stock do Bluefin.

set -uo pipefail

MARKER="${CONFIG_DIRECTORY:-/tmp/files}/scripts/.enable-ogc"

if [ ! -f "$MARKER" ]; then
  echo "kernel OGC desativado (sem marcador .enable-ogc) — kernel stock mantido"
  exit 0
fi

echo "ERRO: marcador .enable-ogc presente, mas a troca de kernel exige" >&2
echo "o stage do akmods no Containerfile (ver REMOVALS.md, secao Kernel OGC)." >&2
echo "Sem isso o script nao sabe baixar os RPMs do kernel com seguranca." >&2
exit 1