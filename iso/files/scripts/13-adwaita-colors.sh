#!/usr/bin/env bash
# auto-adwaita-colors in the ISO: the Adwaita-<color> icon package (all
# 10 variants) from the dpejoh/Adwaita-Colors repo — the one the
# celiopy/auto-adwaita-colors extension complements. We do NOT use the
# extension: gtk-theme-sync (script 11) already switches the icon theme
# to Adwaita-<accent> when the GNOME accent changes, with no shell
# extension.
#
# Integration with MoreWaita (rivenirvana COPR RPM): the repo's
# morewaita.sh splices the variants' Inherits chain to MoreWaita and
# merges the colored mimetypes. Same sequence as phase 12 of the old
# fedorapi: setup -i -g -f (global + custom folders), then morewaita.sh.
#
# FAIL-SOFT: icons are cosmetic — failing here does not break the build.

set -uo pipefail

REPO_TGZ="https://github.com/dpejoh/Adwaita-Colors/archive/refs/heads/main.tar.gz"
echo "=== fedorapi auto-adwaita-colors (Adwaita-Colors + MoreWaita) ==="

if [ ! -d /usr/share/icons/MoreWaita ]; then
  echo "WARN: MoreWaita missing (rivenirvana COPR?) — skipping integration" >&2
  exit 0
fi

TMP_DIR="$(mktemp -d)"
if ! curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 "$REPO_TGZ" \
      | tar -xz -C "$TMP_DIR" --strip-components=1; then
  echo "WARN: Adwaita-Colors download failed — ISO ships without the variants" >&2
  rm -rf "$TMP_DIR"
  exit 0
fi

# Generate the 10 variants from the system Adwaita and install globally
if (cd "$TMP_DIR" && ./setup -i -g -f); then
  echo "Adwaita-<color> variants installed to /usr/share/icons"
  (cd "$TMP_DIR" && ./morewaita.sh) \
    || echo "WARN: morewaita.sh failed (partial integration)" >&2
else
  echo "WARN: Adwaita-Colors setup failed — ISO ships without the variants" >&2
fi
rm -rf "$TMP_DIR"
exit 0
