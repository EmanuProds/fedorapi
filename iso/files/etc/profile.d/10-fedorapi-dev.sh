# fedorapi: ferramentas de desenvolvimento no shell (Go, Bun, uv)
# Carregado em todo login shell via /etc/profile.d (nao precisa mexer
# no ~/.bashrc). Tudo guardado: se a ferramenta faltar, nada quebra.

# Go: a toolchain vem do RPM (golang). GOPATH do usuario = ~/.go
# (padrao que o fedorapi original usava, ex.: ~/.go/bin/gopls);
# fixamos aqui para `go install` escrever em ~/.go/bin.
export GOPATH="$HOME/.go"
export PATH="$HOME/.go/bin:$PATH"

# Bun: binario do sistema em /usr/local/bin (instalado pela ISO,
# ver files/scripts/05-bun.sh). Cria compatibilidade ~/.bun/bin/bun
# (layout que scripts antigos do fedorapi esperavam) se nao existir.
if [ -x /usr/local/bin/bun ] && [ ! -e "$HOME/.bun/bin/bun" ]; then
  mkdir -p "$HOME/.bun/bin" 2>/dev/null || true
  ln -s /usr/local/bin/bun "$HOME/.bun/bin/bun" 2>/dev/null || true
fi
export BUN_INSTALL="$HOME/.bun"
export PATH="$HOME/.bun/bin:$PATH"

# uv + ferramentas do usuario (uv tool install, pip --user etc).
# ~/ .local/bin ja costuma estar no PATH padrao; garantimos aqui.
export PATH="$HOME/.local/bin:$PATH"

# Completions gerados pelas proprias ferramentas (silencioso se faltar)
if command -v uv >/dev/null 2>&1; then
  eval "$(uv generate-shell-completion bash 2>/dev/null)" || true
fi
if command -v bun >/dev/null 2>&1; then
  eval "$(bun completions 2>/dev/null)" || true
fi
