#!/usr/bin/env bash
# markdown-oxide (Markdown LSP for PKM/Obsidian) in the ISO: installed
# via cargo from the official repo (Feel-ix-343/markdown-oxide). There
# is NO package in the Fedora repo nor on crates.io — the "via cargo"
# path is `cargo install --locked --git` (Fedora-repo cargo/rust
# toolchain, following the user's rule: LSPs via repo/COPR, nothing via
# mise).
#
# The rust toolchain is removed afterwards: only the binary stays in
# the image (the ISO dev stack is Go/Python/JS; whoever needs rust
# again runs `dnf install cargo rust`).
#
# FAIL-SOFT: optional LSP — failing here does not break the build.

set -uo pipefail

REPO_GIT="https://github.com/Feel-ix-343/markdown-oxide.git"
echo "=== fedorapi markdown-oxide (via cargo) ==="

if ! dnf -y install cargo rust >/dev/null 2>&1; then
  echo "WARN: cargo/rust installation failed — markdown-oxide skipped" >&2
  exit 0
fi

CARGO_TMP="$(mktemp -d)"
export CARGO_HOME="$CARGO_TMP/cargo"
export CARGO_TERM_COLOR=never

if cargo install --locked --git "$REPO_GIT" markdown-oxide >/dev/null 2>&1; then
  BIN="$CARGO_HOME/bin/markdown-oxide"
  if [ -x "$BIN" ]; then
    install -m 755 "$BIN" /usr/bin/markdown-oxide
    echo "markdown-oxide installed: $(/usr/bin/markdown-oxide --version 2>/dev/null || echo '?')"
  else
    echo "WARN: markdown-oxide binary not found after cargo install" >&2
  fi
else
  echo "WARN: markdown-oxide cargo install failed — skipped (toolchain removed anyway)" >&2
fi

# remove the toolchain (the installed binary does not depend on it)
dnf -y remove cargo rust >/dev/null 2>&1 || true
rm -rf "$CARGO_TMP"
exit 0
