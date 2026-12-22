#!/usr/bin/env bash
# Remoção de pacotes/apps padrão que NÃO devem ir para a ISO fedorapi.
#
# Por que condicional: parte dos pacotes já é excluída pelo Bluefin Classic
# (firefox, gnome-software, yelp...) ou pode não estar na base Silverblue.
# Remover pacote ausente com rpm-ostree quebra o build; aqui só removemos
# o que estiver instalado. Lista espelhada em iso/lists/removals.txt e
# documentada (com sugestões extras) em iso/REMOVALS.md — manter em sync.
# Gerado por /tmp/opencode/gen_removals.py — editar a fonte lá e regenerar.
#
# NÃO remover por engano:
# - gnome-system-monitor (mantido oculto; extensão depende dele)
# - document-scanner, gnome-calendar/weather/clocks, deja-dup (decisão do usuário)
# - pacotes de Active Directory (decisão do usuário)
# - intel-vaapi-driver / intel-media-driver (Epic/Fortnite, mesmo em AMD)

set -uo pipefail

echo "=== fedorapi removals (condicional) ==="

REMOVALS=(
  # --- Exclusões confirmadas ---
  fedora-bookmarks
  fedora-chromium-config
  fedora-chromium-config-gnome
  firefox
  firefox-langpacks
  gnome-shell-extension-background-logo
  gnome-software
  gnome-software-rpm-ostree
  yelp
  # --- Substituídos ---
  gnome-terminal
  ptyxis                         # terminal padrão é o Ghostty (pedido do usuário)
  htop
  vim
  # --- Shells alternativos (também no remove: de recipes/packages.yml) ---
  fish
  zsh
  # --- Apps GNOME removidos ---
  gnome-maps
  gnome-calls
  gnome-contacts
  boxes
  rhythmbox
  cheese
  # --- PDF substituído pelo Papers ---
  evince
  evince-thumbnailer
  evince-previewer
  # --- Suíte Office ---
  libreoffice
  libreoffice-calc
  libreoffice-writer
  libreoffice-impress
  libreoffice-core
  libreoffice-langpack-pt_BR
  libreoffice-langpack-en
  # --- Jogos GNOME (todos) ---
  five-or-more
  four-in-a-row
  iagno
  aisleriot
  gnome-chess
  gnome-mahjongg
  gnome-mines
  gnome-sudoku
  gnome-tetravex
  gnome-klotski
  gnome-robots
  gnome-nibbles
  gnome-letters
  gnome-taquin
  gnome-turtle
  gnome-quadrapassel
  gnome-2048
  # --- Backup duplicado — escolhido o restic ---
  borgbackup
  # --- Fontes asiáticas — base uBlue ---
  google-noto-sans-cjk-fonts
  google-noto-sans-balinese-fonts
  google-noto-sans-egyptian-hieroglyphs-fonts
  google-noto-sans-javanese-fonts
  google-noto-sans-sundanese-fonts
  # --- Fontes asiáticas — Silverblue 45 (vf) ---
  google-noto-sans-cjk-vf-fonts
  google-noto-sans-mono-cjk-vf-fonts
  google-noto-serif-cjk-vf-fonts
  google-noto-sans-khmer-vf-fonts
  google-noto-serif-khmer-vf-fonts
  google-noto-sans-lao-vf-fonts
  google-noto-serif-lao-vf-fonts
  google-noto-sans-thai-vf-fonts
  google-noto-serif-thai-vf-fonts
  google-noto-sans-bengali-vf-fonts
  google-noto-serif-bengali-vf-fonts
  google-noto-sans-devanagari-vf-fonts
  google-noto-serif-devanagari-vf-fonts
  google-noto-sans-kannada-vf-fonts
  google-noto-serif-kannada-vf-fonts
  google-noto-sans-malayalam-vf-fonts
  google-noto-serif-malayalam-vf-fonts
  google-noto-sans-tamil-vf-fonts
  google-noto-serif-tamil-vf-fonts
  google-noto-sans-telugu-vf-fonts
  google-noto-serif-telugu-vf-fonts
  google-noto-sans-oriya-vf-fonts
  google-noto-serif-oriya-vf-fonts
  google-noto-sans-sinhala-vf-fonts
  google-noto-serif-sinhala-vf-fonts
  google-noto-sans-myanmar-vf-fonts
  google-noto-serif-myanmar-vf-fonts
  google-noto-sans-mongolian-vf-fonts
  google-noto-sans-tibetan-vf-fonts
  google-noto-serif-tibetan-vf-fonts
  google-noto-sans-arabic-vf-fonts
  google-noto-naskh-arabic-vf-fonts
  google-noto-sans-hebrew-vf-fonts
  google-noto-serif-hebrew-vf-fonts
  google-noto-sans-armenian-vf-fonts
  google-noto-serif-armenian-vf-fonts
  google-noto-sans-georgian-vf-fonts
  google-noto-serif-georgian-vf-fonts
  # --- Métodos de entrada asiáticos (manter só pt/en) ---
  ibus-mozc
  mozc
  ibus-unikey
  ibus-anthy
  ibus-chewing
  ibus-hangul
  ibus-libpinyin
  # --- Langpacks asiáticos (manter só pt_BR/en) ---
  langpacks-ja
  langpacks-ko
  langpacks-zh_CN
  langpacks-zh_TW
  langpacks-th
  langpacks-vi
)

REMOVED=0
SKIPPED=0
for pkg in "${REMOVALS[@]}"; do
  if rpm -q "$pkg" >/dev/null 2>&1; then
    echo "removendo: $pkg"
    # --noautoremove: não arrastar dependências que a base possa precisar
    if dnf -y remove --noautoremove "$pkg" >/dev/null 2>&1; then
      REMOVED=$((REMOVED + 1))
    else
      echo "WARN: falha ao remover $pkg (seguindo)"
    fi
  else
    echo "ausente (ok, já fora da base): $pkg"
    SKIPPED=$((SKIPPED + 1))
  fi
done

# Repos COPR usados só p/ instalar pacotes no build (ghostty/zed/starship/
# InputPlumber/lsfg-vk/ryzenadj): os .repo correspondentes não vão para a
# imagem final. Oficiais (docker/rpmfusion/terra via pacotes de release) ficam.
rm -f /etc/yum.repos.d/*ghostty* /etc/yum.repos.d/*pgdev* /etc/yum.repos.d/*atim*starship* /etc/yum.repos.d/*shadowblip* /etc/yum.repos.d/*jackgreiner* /etc/yum.repos.d/*shdwchn10* 2>/dev/null || true

echo "removals concluído: ${REMOVED} removidos, ${SKIPPED} já ausentes"
