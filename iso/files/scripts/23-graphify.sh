#!/usr/bin/env bash
# Graphify CLI (PyPI package graphifyy, command graphify) installed
# system-wide via uv tool. Fedora 45 ships Python 3.15, but graphifyy
# requires Python <3.15, so uv provisions a managed 3.14 under
# /usr/lib/fedorapi (persists in the image, unlike /root or /usr/local).

set -uo pipefail

echo "=== fedorapi Graphify CLI ==="

if ! command -v uv >/dev/null 2>&1; then
  echo "WARN: uv missing — Graphify CLI skipped" >&2
  exit 0
fi

UV_ROOT=/usr/lib/fedorapi
UV_CACHE="$(mktemp -d)"
trap 'rm -rf "$UV_CACHE"' EXIT
export UV_PYTHON_INSTALL_DIR="$UV_ROOT/uv-python"
export UV_TOOL_DIR="$UV_ROOT/uv-tools"
export UV_TOOL_BIN_DIR=/usr/bin
export UV_CACHE_DIR="$UV_CACHE"

if ! uv python install 3.14 --no-bin; then
  echo "WARN: uv could not provision Python 3.14 — Graphify CLI skipped" >&2
  exit 0
fi
PY314="$(uv python find 3.14 --managed-python 2>/dev/null || true)"
if [ -z "$PY314" ]; then
  echo "WARN: managed Python 3.14 not found — Graphify CLI skipped" >&2
  exit 0
fi

if uv tool install --force 'graphifyy[mcp]' --python "$PY314"; then
  SHEBANG="$(head -n 1 /usr/lib/fedorapi/uv-tools/graphifyy/bin/graphify 2>/dev/null || true)"
  case "$SHEBANG" in
    "#!$UV_PYTHON_INSTALL_DIR/"*) ;;
    *) echo "WARN: graphify shebang points outside $UV_PYTHON_INSTALL_DIR: $SHEBANG" >&2 ;;
  esac
  echo "graphify installed: $(/usr/bin/graphify --version 2>/dev/null || echo '?')"
else
  echo "WARN: uv tool install graphifyy failed — Graphify CLI skipped" >&2
fi
exit 0
