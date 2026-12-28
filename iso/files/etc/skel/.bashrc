#
# ~/.bashrc — fedorapi skeleton (generic: no per-user paths)
#

# Local user tools (Marksman, uv, etc.)
export PATH="$HOME/.local/bin:$PATH"

# Bun (replaces Node.js + npm) — prepended last so Bun wins over ~/.local/bin
export PATH="$HOME/.bun/bin:$PATH"

# Google Cloud SDK
export PATH="$HOME/google-cloud-sdk/bin:$PATH"

# Go: GOPATH/GOMODCACHE in ~/.go (not the default ~/go).
# Placed BEFORE the interactive return so it applies to non-interactive
# shells too (bash -c, scripts, ssh, LLMs/opencode).
export GOPATH="$HOME/.go"
export GOMODCACHE="$GOPATH/pkg/mod"
export BASH_ENV="$HOME/.bashrc"
case ":$PATH:" in
    *":$GOPATH/bin:"*) ;;
    *) export PATH="$GOPATH/bin:$PATH" ;;
esac

# If not interactive, stop here.
[[ $- != *i* ]] && return

# Custom aliases
if [ -f ~/.shell_aliases ]; then
    . ~/.shell_aliases
fi

alias ls='ls --color=auto'
alias grep='grep --color=auto'

# Starship
command -v starship >/dev/null 2>&1 && eval "$(starship init bash)"


# Load Angular CLI autocompletion for interactive shells.
# Guards (2026-12-21): ng (Angular via mise/bun) and cargo (rustup) are
# per-user on the reference machine; without them, a new shell must not
# print an error on every open.
if [[ $- == *i* ]] && command -v ng >/dev/null 2>&1; then
  source <(ng completion script)
fi
[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"
