#!/usr/bin/env bash
# auto-adwaita-colors na ISO: o pacote de ícones Adwaita-<cor> (as 10
# variantes) do repo dpejoh/Adwaita-Colors — aquele que a extensão
# celiopy/auto-adwaita-colors complementa. NÃO usamos a extensão: o
# gtk-theme-sync (script 11) já troca o icon-theme para Adwaita-<accent>
# quando o accent do GNOME muda, sem shell extension.
#
# Integração com o MoreWaita (RPM do COPR rivenirvana): o morewaita.sh do
# repo emenda a cadeia Inherits das variantes para o MoreWaita e mescla os
# mimetypes coloridos. Sequência igual à fase 12 do fedorapi antigo:
# setup -i -g -f (global + folders customizados) e depois morewaita.sh.
#
# FAIL-SOFT: ícones são cosméticos — falha aqui não derruba o build.

set -uo pipefail

REPO_TGZ="https://github.com/dpejoh/Adwaita-Colors/archive/refs/heads/main.tar.gz"
echo "=== fedorapi auto-adwaita-colors (Adwaita-Colors + MoreWaita) ==="

if [ ! -d /usr/share/icons/MoreWaita ]; then
  echo "WARN: MoreWaita ausente (COPR rivenirvana?) — pulando integração" >&2
  exit 0
fi

TMP_DIR="$(mktemp -d)"
if ! curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 "$REPO_TGZ" \
      | tar -xz -C "$TMP_DIR" --strip-components=1; then
  echo "WARN: download do Adwaita-Colors falhou — ISO segue sem as variantes" >&2
  rm -rf "$TMP_DIR"
  exit 0
fi

# Gera as 10 variantes a partir do Adwaita do sistema e instala global
if (cd "$TMP_DIR" && ./setup -i -g -f); then
  echo "variantes Adwaita-<cor> instaladas em /usr/share/icons"
  (cd "$TMP_DIR" && ./morewaita.sh) \
    || echo "WARN: morewaita.sh falhou (integração parcial)" >&2
else
  echo "WARN: setup do Adwaita-Colors falhou — ISO segue sem as variantes" >&2
fi
rm -rf "$TMP_DIR"
exit 0