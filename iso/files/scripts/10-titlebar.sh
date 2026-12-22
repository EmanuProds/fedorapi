#!/usr/bin/env bash
# OpenCode Desktop titlebar patch, applied AT BUILD TIME.
#
# Why at build time: on the immutable ISO there is no runtime patching
# (the /usr/lib/opencode-desktop/app.asar is read-only and updates only
# arrive as a new image). The vendored Go source lives in
# /usr/lib/fedorapi/titlebar (copy of
# opencode-hardness/patch/titlebar — keep in sync when updating there)
# and is compiled here with the golang installed by the previous build
# layers.
#
# FAIL-SOFT on purpose: if an OpenCode update changes the UI and a patch
# anchor disappears, the binary aborts WITHOUT touching the asar and
# this script just warns and moves on — the ISO ships with a working
# Desktop (just without the titlebar tweak) instead of breaking the
# build. Fix = commit in the patch repo; the next build (weekly CI or
# local) ships corrected.

set -uo pipefail

SRC_DIR="/usr/lib/fedorapi/titlebar"

echo "=== fedorapi OpenCode Desktop titlebar patch (build) ==="

# Only runs if the Desktop (08-opencode.sh RPM) is present.
ASAR_FOUND=""
for cand in /usr/lib/opencode-desktop/app.asar \
            /usr/lib/opencode-desktop/resources/app.asar \
            /opt/opencode-desktop/app.asar; do
  [ -f "$cand" ] && ASAR_FOUND="$cand" && break
done
if [ -z "$ASAR_FOUND" ]; then
  echo "WARN: Desktop app.asar not found — skipping patch" >&2
  exit 0
fi
if ! command -v go >/dev/null 2>&1; then
  echo "WARN: go not found at build time — skipping patch" >&2
  exit 0
fi
if [ ! -f "$SRC_DIR/main.go" ]; then
  echo "WARN: patch Go source missing in $SRC_DIR — skipping" >&2
  exit 0
fi

TMP_BIN="$(mktemp)"
export GOCACHE="$(mktemp -d)"
export GOPROXY=off
export GOFLAGS=-mod=mod

if ! (cd "$SRC_DIR" && go build -o "$TMP_BIN" .); then
  echo "WARN: go build of the patch failed — skipping (ISO without patch)" >&2
  exit 0
fi

if OPENCODE_PATCH_HOME=/tmp/titlebar-state "$TMP_BIN"; then
  echo "titlebar patch applied at build time"
else
  echo "WARN: patch not applied (bundle changed?) — ISO moves on without it" >&2
fi
rm -f "$TMP_BIN"
exit 0
