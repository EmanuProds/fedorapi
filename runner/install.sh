#!/usr/bin/env bash
# Installs (once, with a password prompt) the local-runner artifacts of
# fedorapi: privileged ISO-pipeline wrapper + minimal sudoers entry.
# Run from the repo root:  bash runner/install.sh
#
# What it installs:
#   /usr/local/libexec/fedorapi-iso-priv.sh        (wrapper, 0755 root)
#   /usr/local/libexec/fedorapi-titanoboa-build_iso.sh (vendored, 0440 root)
#   /etc/sudoers.d/fedorapi-iso                    (1 line, 0440 root)
#
# To UNINSTALL:
#   sudo rm /usr/local/libexec/fedorapi-iso-priv.sh \
#           /usr/local/libexec/fedorapi-titanoboa-build_iso.sh \
#           /etc/sudoers.d/fedorapi-iso

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

sudo install -D -m 0755 -o root -g root \
  "$REPO_ROOT/runner/fedorapi-iso-priv.sh" \
  /usr/local/libexec/fedorapi-iso-priv.sh

sudo install -D -m 0440 -o root -g root \
  "$REPO_ROOT/runner/titanoboa-build_iso.sh" \
  /usr/local/libexec/fedorapi-titanoboa-build_iso.sh

sudo install -D -m 0440 -o root -g root \
  "$REPO_ROOT/runner/fedorapi-iso.sudoers" \
  /etc/sudoers.d/fedorapi-iso

# Validate sudoers syntax (failing here = nothing was actually granted,
# even though the file is already installed; visudo -c warns).
sudo visudo -c

echo
echo "== installed. Test (no password prompt): =="
sudo -n /usr/local/libexec/fedorapi-iso-priv.sh status
