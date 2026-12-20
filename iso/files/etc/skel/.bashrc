#
# ~/.bashrc — fedorapi skeleton (genérico: sem paths por usuário)
#

# Bun (replaces Node.js + npm)
export PATH="$HOME/.bun/bin:$PATH"

# Marksman (Markdown LSP)
export PATH="$HOME/.local/bin:$PATH"

# Google Cloud SDK
export PATH="$HOME/google-cloud-sdk/bin:$PATH"

# Go: GOPATH/GOMODCACHE em ~/.go (e não no padrão ~/go).
# Fica ANTES do return interativo para valer em shells não-interativos
# (bash -c, scripts, ssh, LLMs/opencode).
export GOPATH="$HOME/.go"
export GOMODCACHE="$GOPATH/pkg/mod"
export BASH_ENV="$HOME/.bashrc"
case ":$PATH:" in
    *":$GOPATH/bin:"*) ;;
    *) export PATH="$GOPATH/bin:$PATH" ;;
esac

# Se não for interativo, para aqui.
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
if [[ $- == *i* ]]; then
  source <(ng completion script)
fi
. "$HOME/.cargo/env"
