#!/usr/bin/env bash
# JetBrainsMono Nerd Font na ISO: o skel define monospace-font-name
# 'JetBrainsMono Nerd Font 11' (dconf + Zed + Ghostty), mas o Fedora NÃO
# pacotiza a variante Nerd (e o pacote nerd-fonts da Terra não inclui
# JetBrains Mono — ver lists/phases.txt do fedorapi antigo). Baixamos o
# release oficial (ryanoasis/nerd-fonts) em tempo de build e instalamos
# system-wide em /usr/local/share/fonts.
# FAIL-SOFT: sem a fonte, tudo cai no monospace default (funciona, feio).

set -uo pipefail

URL="https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip"
DEST="/usr/local/share/fonts/JetBrainsMonoNerdFont"

echo "=== fedorapi JetBrainsMono Nerd Font ==="

TMP="$(mktemp -d)"
if curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
      -o "$TMP/JetBrainsMono.zip" "$URL" \
   && python3 -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' \
        "$TMP/JetBrainsMono.zip" "$TMP"; then
  mkdir -p "$DEST"
  # o zip traz uma pasta JetBrainsMono/ (TTFs aninhados) — normaliza
  find "$TMP" -name "*.ttf" -exec install -m 644 {} "$DEST/" \;
  fc-cache -f "$DEST" >/dev/null 2>&1 || true
  echo "JetBrainsMono Nerd Font instalada em $DEST ($(find "$DEST" -name '*.ttf' | wc -l) TTFs)"
else
  echo "WARN: download/extração da JetBrainsMono Nerd Font falhou — seguindo sem ela" >&2
fi
rm -rf "$TMP"
exit 0