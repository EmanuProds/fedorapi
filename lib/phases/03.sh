# Phase 3: Bun (global) + Python/uv (toolchains). No mise, no npm/pipx.

_f0=$FAIL_COUNT

# Bun: global install (official installer) — mandatory runtime for node/npm/etc.
if [ ! -x "$SUH/.bun/bin/bun" ]; then
  try_warn run_spin "installing bun" as_user bash -c 'curl -fsSL https://bun.sh/install | bash'
fi
if [ -x "$SUH/.bun/bin/bun" ]; then
  ln -sfn "$SUH/.bun/bin/bun" /usr/local/bin/bun 2>/dev/null || true
  ln -sfn "$SUH/.bun/bin/bunx" /usr/local/bin/bunx 2>/dev/null || true
  ok "bun installed ($SUH/.bun/bin/bun)"

  # node runs via bun (no separate nodejs). Wrapper keeps --version working.
  install -d -m 755 -o "$SUDO_USER" -g "$(id -gn "$SUDO_USER")" "$SUH/.local/bin"
  cat > "$SUH/.local/bin/node" <<NODEEOF
#!/usr/bin/env bash
# node shim backed by Bun (npm removed; node runs via bun)
case "\$1" in
  --version|-v|version)
    exec "$SUH/.bun/bin/bun" -e 'console.log(process.version)'
    ;;
esac
exec "$SUH/.bun/bin/bun" "\$@"
NODEEOF
  chmod +x "$SUH/.local/bin/node"
  chown "$SUDO_USER:$(id -gn "$SUDO_USER")" "$SUH/.local/bin/node"
  ln -sfn "$SUH/.local/bin/node" /usr/local/bin/node 2>/dev/null || true
  ok "node shim (bun-backed) installed"
else
  warn "bun not installed"
fi

# Python: system package (dnf) + uv (dnf) for global tooling.
command -v python3 >/dev/null 2>&1 && ok "python3 available ($(python3 --version))" || warn "python3 not found"
command -v uv >/dev/null 2>&1 && ok "uv available ($(uv --version))" || warn "uv not found (install via dnf)"

# Bun globals from npm.txt (opencode CLI, prettier, etc.) — bun is the mandatory runtime.
if [ -x "$SUH/.bun/bin/bun" ] && [ -s "$LISTS/npm.txt" ]; then
  mapfile -t BUNGS < <(read_list "$LISTS/npm.txt")
  BUNGS_MISSING=()
  for p in "${BUNGS[@]:-}"; do [ -z "$p" ] && continue; "$SUH/.bun/bin/bun" pm -g ls --depth=0 2>/dev/null | grep -q "$p@" || BUNGS_MISSING+=("$p"); done
  if [ "${#BUNGS_MISSING[@]}" -gt 0 ]; then
    try_warn run_spin "installing bun globals" as_user "$SUH/.bun/bin/bun" add -g --silent --allow-scripts=@opencode/cli "${BUNGS_MISSING[@]}"
  else
    ok "bun globals already installed — skipping"
  fi
  opencode_cli_heal
fi

# uv tools (python tooling) — replaces pipx.
if command -v uv >/dev/null 2>&1; then
  rpm_installed python3-devel || try_warn dnf install -y python3-devel
  for t in basedpyright ruff ty graphifyy; do
    if as_user uv tool list 2>/dev/null | grep -q "^$t "; then
      ok "uv tool $t already installed — skipping"
    else
      try_warn run_spin "uv tool install $t" as_user uv tool install --force "$t"
    fi
  done
fi

phase_end "$_f0" "toolchains ready"