#!/usr/bin/env bash
# usage (jdx/usage — same author as mise) in the ISO: official binary
# from the GitHub releases. There is NO 'usage' package in the Fedora
# repos (nor in the known COPR) and the user vetoed mise-based installs
# — so the path is the official release binary, in the pattern of
# scripts 03/05/09.
#
# The asset URL changes every release (versioned name), so it is
# resolved at build time. PRIMARY SOURCE: /etc/fedorapi/releases.env,
# written by the workflow ("Resolve releases" step) with the
# AUTHENTICATED github.token — the unauthenticated GitHub API
# rate-limits (403) the runners' shared IP and was the cause of this
# asset's silent failure (2026-12-20 builds). The API is a fallback for
# local builds outside the workflow only.
#
# The tarball carries `usage` + the man page; the completions
# (bash/zsh/fish) are separate assets — we install bash's (the ISO
# shell).
#
# FAIL-SOFT: convenience tool — failing here does not break the build.

set -uo pipefail

REL_ENV="/etc/fedorapi/releases.env"
API_URL="https://api.github.com/repos/jdx/usage/releases/latest"
echo "=== fedorapi usage (official binary) ==="

TMP_DIR="$(mktemp -d)"

rel_url() { # rel_url <KEY> — value written by the workflow (no rate-limit)
  if [ -f "$REL_ENV" ]; then
    sed -n "s/^$1=//p" "$REL_ENV" | head -1
  fi
}

API_JSON=""
api_resolve() { # api_resolve <name-suffix> — unauthenticated fallback (may rate-limit)
  if [ -z "$API_JSON" ]; then
    API_JSON="$(curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 "$API_URL" 2>/dev/null || true)"
  fi
  printf '%s' "$API_JSON" | python3 -c 'import json,sys
suffix = sys.argv[1]
try:
    rel = json.load(sys.stdin)
    for a in rel.get("assets", []):
        if a["name"].endswith(suffix):
            print(a["browser_download_url"]); break
except Exception:
    pass' "$1" 2>/dev/null || true
}

TAR_URL="$(rel_url USAGE_TAR_URL)"
[ -n "$TAR_URL" ] || TAR_URL="$(api_resolve "x86_64-unknown-linux-gnu.tar.gz")"
if [ -z "$TAR_URL" ]; then
  echo "WARN: could not find the usage linux x86_64 asset (neither releases.env nor API)" >&2
  rm -rf "$TMP_DIR"
  exit 0
fi

if curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
      -o "$TMP_DIR/usage.tar.gz" "$TAR_URL" \
   && tar -xzf "$TMP_DIR/usage.tar.gz" -C "$TMP_DIR" usage usage.1 2>/dev/null \
   && [ -f "$TMP_DIR/usage" ]; then
  install -m 755 "$TMP_DIR/usage" /usr/bin/usage
  [ -f "$TMP_DIR/usage.1" ] && install -m 644 -D "$TMP_DIR/usage.1" \
    /usr/share/man/man1/usage.1
  # bash completion (separate asset; optional)
  COMP_URL="$(rel_url USAGE_BASH_COMP_URL)"
  [ -n "$COMP_URL" ] || COMP_URL="$(api_resolve "usage.bash")"
  if [ -n "$COMP_URL" ] \
     && curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 30 \
          -o "$TMP_DIR/usage.bash" "$COMP_URL"; then
    install -m 644 -D "$TMP_DIR/usage.bash" \
      /usr/share/bash-completion/completions/usage
  fi
  echo "usage installed: $(/usr/bin/usage --version 2>/dev/null || echo '?')"
else
  echo "WARN: usage installation failed — see build log" >&2
fi
rm -rf "$TMP_DIR"
exit 0
