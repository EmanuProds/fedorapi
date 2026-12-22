#!/usr/bin/env bash
# JetBrainsMono Nerd Font in the ISO: skel sets monospace-font-name to
# 'JetBrainsMono Nerd Font 11' (dconf + Zed + Ghostty), but Fedora does
# NOT package the Nerd variant (and Terra's nerd-fonts package does not
# include JetBrains Mono — see lists/phases.txt of the old fedorapi).
# We download the official release (ryanoasis/nerd-fonts) at build time
# and install it system-wide to /usr/share/fonts.
# FAIL-SOFT: without the font everything falls back to the default
# monospace (works, ugly).

set -uo pipefail

URL="https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip"
DEST="/usr/share/fonts/JetBrainsMonoNerdFont"

echo "=== fedorapi JetBrainsMono Nerd Font ==="

TMP="$(mktemp -d)"
if curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
      -o "$TMP/JetBrainsMono.zip" "$URL" \
   && python3 -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' \
        "$TMP/JetBrainsMono.zip" "$TMP"; then
  mkdir -p "$DEST"
  # the zip carries a JetBrainsMono/ folder (nested TTFs) — flatten
  find "$TMP" -name "*.ttf" -exec install -m 644 {} "$DEST/" \;
  fc-cache -f "$DEST" >/dev/null 2>&1 || true
  echo "JetBrainsMono Nerd Font installed to $DEST ($(find "$DEST" -name '*.ttf' | wc -l) TTFs)"
else
  echo "WARN: JetBrainsMono Nerd Font download/extraction failed — continuing without it" >&2
fi
rm -rf "$TMP"
exit 0
