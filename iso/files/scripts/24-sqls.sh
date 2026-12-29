#!/usr/bin/env bash
# sqls (SQL LSP) installed system-wide via Go. Fedora 45 ships Go 1.27,
# which builds sqls (github.com/sqls-server/sqls) cleanly.

set -uo pipefail

echo "=== fedorapi sqls (SQL LSP) ==="

if [ -x /usr/bin/sqls ]; then
  echo "sqls already present: $(/usr/bin/sqls --version 2>/dev/null || echo '?')"
  exit 0
fi

if ! command -v go >/dev/null 2>&1; then
  dnf -y install golang || { echo "WARN: could not install golang — sqls skipped" >&2; exit 0; }
fi

TMP_CACHE="$(mktemp -d)"
trap 'rm -rf "$TMP_CACHE"' EXIT

if GOBIN=/usr/bin GOMODCACHE="$TMP_CACHE" go install github.com/sqls-server/sqls@latest; then
  echo "sqls installed: $(/usr/bin/sqls --version 2>/dev/null || echo '?')"
else
  echo "WARN: go install sqls failed — SQL LSP skipped" >&2
fi
exit 0
