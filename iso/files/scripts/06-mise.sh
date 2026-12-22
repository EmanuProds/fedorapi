#!/usr/bin/env bash
# mise in the ISO: the user's ~/.bashrc runs `mise activate bash`
# (see Dotfiles/home/.bashrc) and the mise package in the repos comes
# from Terra. To not depend on the repo at build time, we install the
# official binary via the mise.run installer with a temporary HOME and
# copy it to /usr/bin (on PATH for every login).

set -uo pipefail

echo "=== fedorapi mise ==="

if command -v mise >/dev/null 2>&1; then
  echo "mise already present: $(mise --version 2>/dev/null | head -1)"
  exit 0
fi

TMP_HOME="$(mktemp -d)"
if HOME="$TMP_HOME" curl -fsSL https://mise.run | HOME="$TMP_HOME" sh >/dev/null 2>&1 \
   && [ -x "$TMP_HOME/.local/bin/mise" ]; then
  install -m 755 "$TMP_HOME/.local/bin/mise" /usr/bin/mise
  echo "mise installed: $(/usr/bin/mise --version 2>/dev/null | head -1)"
else
  echo "WARN: mise installation failed — ISO ships without it;" >&2
  echo "WARN: does ~/.bashrc tolerate its absence? check before expecting support." >&2
fi
rm -rf "$TMP_HOME"
