#!/usr/bin/env bash
# Chairlift (the Control Center) built from source with FedoraPI branding.
#
# Why: the Updates-page wordmark is embedded in the binary (go:embed
# assets/*.svg) - no file shipped by the image can change it. Upstream is
# GPL-3.0 and pure Go (CGO_ENABLED=0, GTK through puregotk), so the image
# builds it at a pinned tag and installs it in /usr (the Makefile install
# target supports DESTDIR). The two wordmark SVGs are swapped for the
# official Fedora wordmark (geometry from the Fedora 45 fedora-logos RPM).

set -euo pipefail

# Lean images may not ship the build toolchain. Install git/golang (and
# make, if missing) on demand and remove them again at the end so they
# do not leak into the final image.
CHAIRLIFT_BUILD_DEPS=()
if ! command -v git >/dev/null 2>&1; then
  dnf -y install git
  CHAIRLIFT_BUILD_DEPS+=(git)
fi
if ! command -v go >/dev/null 2>&1; then
  dnf -y install golang
  CHAIRLIFT_BUILD_DEPS+=(golang)
fi
if ! command -v make >/dev/null 2>&1; then
  dnf -y install make
  CHAIRLIFT_BUILD_DEPS+=(make)
fi

echo "=== fedorapi chairlift (from source) ==="

CHAIRLIFT_TAG=v26.12.11
SRC="$(mktemp -d)"
trap 'rm -rf "$SRC"' EXIT

git clone --depth 1 --branch "$CHAIRLIFT_TAG" \
  https://github.com/projectbluefin/chairlift "$SRC/chairlift"
cd "$SRC/chairlift"

# Fedora wordmark in Chairlift's own 500x240 viewBox: white lettering for
# the dark theme, Fedora navy for the light theme.
cp /usr/share/fedorapi/chairlift-wordmark-dark.svg \
   internal/firstrun/assets/bluefin-wordmark-dark.svg
cp /usr/share/fedorapi/chairlift-wordmark-light.svg \
   internal/firstrun/assets/bluefin-wordmark-light.svg

# FedoraPI fork patches (single place to review on upstream bumps):
# develop-stream labels for our stable<->develop channels, and hiding
# the changelog row (it compares against the upstream Bluefin SBOM).
for p in /usr/share/fedorapi/chairlift-patches/*.patch; do
  [ -f "$p" ] || continue
  echo "applying chairlift patch: $p"
  git apply --whitespace=nowarn "$p"
done

# install depends on build. PREFIX defaults to /usr: binaries, helpers,
# schemas, polkit actions, desktop entry, icons and config.yml.
make install DESTDIR=/

# make install skips schema compilation under DESTDIR on purpose (a cache
# with only Chairlift's schemas would break GSettings for everything
# else); compile the full system directory instead.
glib-compile-schemas /usr/share/glib-2.0/schemas
gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true

# Brand what make install just wrote: 18-rebrand.sh runs earlier in the
# image build, so its edits do not reach these files.

# The wrapper execs `chairlift` from PATH; with the brew cask still in
# the user's home, /home/linuxbrew could win and launch the unpatched
# binary. Pin the image binary (the brew shellenv above it stays).
if [ -f /usr/bin/chairlift-wrapper ]; then
  sed -i 's|^exec chairlift |exec /usr/bin/chairlift |' /usr/bin/chairlift-wrapper
fi

DESKTOP=/usr/share/applications/io.projectbluefin.chairlift.desktop
if [ -f "$DESKTOP" ]; then
  sed -i 's/^Icon=io\.projectbluefin\.chairlift$/Icon=ublue-docs/' "$DESKTOP"
  sed -i 's/Bluefin/FedoraPI/g' "$DESKTOP"
fi
for p in /usr/share/polkit-1/actions/io.projectbluefin.chairlift.*.policy; do
  [ -f "$p" ] || continue
  sed -i 's|<vendor>Project Bluefin</vendor>|<vendor>FedoraPI</vendor>|' "$p"
done
CFG=/usr/share/chairlift/config.yml
if [ -f "$CFG" ]; then
  sed -i \
    -e 's|https://docs.projectbluefin.io/|https://github.com/EmanuProds/fedorapi|' \
    -e 's|https://ask.projectbluefin.io/|https://github.com/EmanuProds/fedorapi/discussions|' \
    -e 's|https://github.com/projectbluefin/dakota/issues|https://github.com/EmanuProds/fedorapi/issues|' \
    "$CFG"
fi
# Remove any build toolchain we installed on demand (lean edition).
if [ "${#CHAIRLIFT_BUILD_DEPS[@]}" -gt 0 ]; then
  dnf -y remove "${CHAIRLIFT_BUILD_DEPS[@]}" >/dev/null 2>&1 || true
fi

exit 0
