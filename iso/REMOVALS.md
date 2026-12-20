# fedorapi-iso — lista de remoção (e sugestões)

Este arquivo registra tudo que foi **removido** da imagem, o que é
**mantido só que oculto**, o que você decidiu **manter** e **sugestões**
do que ainda pode remover.

Onde cada remoção acontece:

| Onde | O que cobre |
|---|---|
| `recipes/packages.yml` (`remove:`) | Pacotes garantidos na base Bluefin/uBlue: `fish`, `zsh`, `htop`, `vim`, `firefox-langpacks`, `borgbackup` |
| `files/scripts/02-removals.sh` | Todo o resto, de forma condicional (só remove se estiver instalado — não quebra o build). 104 pacotes |
| `lists/removals.txt` | Espelho legível da lista do script. **Editar os dois juntos** |

---

## 1. Removido — confirmado por você

| Pacote | Motivo / substituto |
|---|---|
| `fedora-bookmarks` | Bookmarks padrão do Fedora |
| `fedora-chromium-config` + `-gnome` | Config do Chromium (não será usado) |
| `firefox` + `firefox-langpacks` | Sem Firefox RPM. Navegadores = Chrome/Edge (flatpak) |
| `gnome-shell-extension-background-logo` | Logo de fundo estético |
| `gnome-software` + `gnome-software-rpm-ostree` | Loja substituída pelo Bazaar (Bluefin já faz isso) |
| `yelp` | Ajuda/documentação GNOME |
| `gnome-terminal` | Substituído pelo **Ghostty** |
| `htop` | Substituído pelo **btop** |
| `vim` | Substituído pelo **nano** (o `vim-minimal` da base pode ficar se algo depender dele — sem problema) |
| `fish`, `zsh` | Shells alternativos — fica só o bash |
| `gnome-maps` | Mapas GNOME |
| `gnome-calls` | Chamadas |
| `gnome-contacts` | Contatos |
| `boxes` (GNOME Boxes) | Substituído pelo **virt-manager** |
| `rhythmbox` | Player de música padrão |
| `cheese` (GNOME Cheese) | Câmera fotográfica |
| `evince` + `-thumbnailer` + `-previewer` | Substituído pelo **Papers** (pdf padrão) |
| `libreoffice` e módulos (calc/writer/impress/core/langpacks) | Suíte Office — você não usa |
| Todos os jogos GNOME | `gnome-sudoku`, `gnome-mines`, `gnome-chess`, `iagno`, `aisleriot`, `five-or-more`, `four-in-a-row`, `gnome-mahjongg`, `gnome-tetravex`, `gnome-klotski`, `gnome-robots`, `gnome-nibbles`, `gnome-letters`, `gnome-taquin`, `gnome-turtle`, `gnome-quadrapassel`, `gnome-2048` |
| `borgbackup` | Backup duplicado — **escolhido o `restic`** (fica no `install:`) |

### Fontes e entrada de outros idiomas — remover (fica só pt-BR/en)

- Fontes asiáticas da base uBlue: `google-noto-sans-cjk-fonts`, `-balinese-`, `-javanese-`, `-sundanese-` (e `-egyptian-hieroglyphs-`, do mesmo grupo regional — também não é pt/en).
- Fontes asiáticas do Silverblue 45 (variantes `-vf`): CJK (sans/serif/mono), khmer, lao, thai, bengali, devanagari, kannada, malayalam, tamil, telugu, oriya, sinhala, myanmar, mongolian, tibetan, arabic, hebrew, armenian, georgian (sans + serif onde existe).
- Métodos de entrada asiáticos: `ibus-mozc`, `mozc`, `ibus-unikey`, `ibus-anthy`, `ibus-chewing`, `ibus-hangul`, `ibus-libpinyin`.
- Langpacks asiáticos: `langpacks-ja`, `-ko`, `-zh_CN`, `-zh_TW`, `-th`, `-vi`.

Fica de fora de propósito: `google-noto-sans-ethiopic-*` (Etiópia — África, não Ásia). Se quiser tirar também, é só acrescentar na lista.

## 2. Mantido instalado, mas OCULTO do menu

O programa funciona (terminal, extensão, comando), só não aparece na
lista de aplicativos. Feito com `NoDisplay=true` no arquivo `.desktop`
em `files/usr/share/applications/`:

| Programa | Por que manter | Arquivo |
|---|---|---|
| `gnome-system-monitor` | Sua extensão de recursos depende dele. **Atenção:** o Bluefin exclui esse pacote — por isso ele entrou no `install:` de `packages.yml` | `org.gnome.SystemMonitor.desktop` |
| `btop` | Monitor de processos no terminal (no lugar do htop) | `btop.desktop` |
| `nano` | Editor de texto no terminal (no lugar do vim) | `nano.desktop` |

## 3. Mantido por decisão sua (NÃO remover)

| Pacote | Observação |
|---|---|
| `gnome-calendar`, `gnome-weather`, `gnome-clocks` | Apps padrão que você quer manter |
| `deja-dup` | Backup com interface — mantido mesmo com `restic` no terminal |
| `document-scanner` | Scanner — mantido (o `simple-scan` também continua; se um dia quiser, dá para tirar um dos dois) |
| `adcli`, `krb5-workstation`, `sssd-nfs-idmap`, `oddjob-mkhomedir`, `autofs`, `samba-winbind-clients`, `samba-winbind-modules` | Active Directory mantido |
| `intel-vaapi-driver`, `intel-media-driver` | Ver seção Fortnite abaixo |

## 4. Epic Games Launcher / Fortnite — por que o "driver Intel" fica

Resumo da busca (memória persistente não tinha registro; confirmado no
seu Fedora local e no guia oficial):

- No seu sistema atual estão instalados `intel-media-driver`,
  `libva-intel-driver` e `libva-intel-media-driver`, apesar da GPU ser
  AMD Vega 7 — coerente com a sua experiência de que sem isso o
  Fortnite não roda.
- O guia oficial do Fortnite no Linux (Epic/EAC v2, lançado dez/2026)
  exige o parâmetro **`intel_iommu=on` no kernel mesmo em AMD**. A flag
  não configura nada no hardware AMD — o anti-cheat apenas verifica que
  ela está presente. O IOMMU real é o AMD-Vi, ligado na BIOS.
- Por isso a ISO mantém `intel-vaapi-driver` + `intel-media-driver` no
  `install:` (inofensivo em AMD: só fica um driver VAAPI sem uso) e o
  arquivo `files/etc/kernel/cmdline.d/10-ideapad.conf` já traz:
  `intel_iommu=on`, `iommu.passthrough=0`, `lockdown=integrity`,
  `sysctl.kernel.kexec_load_disabled=1` (além dos parâmetros do Ideapad).

**Ainda falta para jogar (BIOS, não dá para fazer pela ISO):**
Secure Boot ligado com chaves reconhecidas, TPM 2.0 ligado e IOMMU
(AMD-Vi) ligado na BIOS.

**Epic Games Launcher na ISO — resolvido (AppImage oficial):**
pesquisa em dez/2026 confirma que a Epic **não publica `.rpm`
oficial** — para Fedora 43+ o canal suportado é o **AppImage**
(o `.deb` é só Ubuntu/Debian; a página oficial lista exatamente
isso). Existe RPM comunitário atualizado (DXVSI/egl-fedora,
0.130.0 p/ FC45) e flatpak comunitário no Flathub
(`com.epicgames.launcher`), mas nenhum dos dois é oficial/assinado
pela Epic — por isso não foram usados.
A integração escolhida (`files/scripts/03-epic.sh`): baixa o
AppImage oficial em tempo de build para `/opt/fedorapi/` e instala
o wrapper `/usr/bin/epic-games-launcher`, que na primeira execução
copia o AppImage para `~/Applications/` e passa a rodar essa cópia
— assim o **auto-update do launcher funciona** mesmo no sistema
imutável (em `/usr` somente-leitura ele falharia). O `.desktop`
fica em `files/usr/share/applications/epic-games-launcher.desktop`.
Notas: a versão 0.139.0 estava ativa na pesquisa; o launcher é
**Preview/beta** e se atualiza quase todo dia (a cópia em
`~/Applications` recebe as updates, a embutida fica como reserva);
o launcher baixa o GE-Proton por conta própria na primeira
instalação de jogo.

## Kernel OGC (Bazzite) — avaliação: dev e dia a dia

**Veredito: não atrapalha desenvolvimento nem uso diário, por desenho.**
O kernel OGC é o kernel Fedora da mesma versão + patches de gaming
revisados "upstream-first" pela Open Gaming Collective, assinado pela
chave do Universal Blue. É o kernel usado no dia a dia pelos usuários
de desktop do Bazzite. Ferramentas de dev (gcc/go/uv/podman/docker/vm)
rodam em userspace/containers e não dependem de kernel customizado;
neste hardware (AMD integrada, sem NVIDIA/DKMS) não há módulo externo
para recompilar. Caveats honestos: (1) a cadência de atualização do
kernel passa a seguir os builds OGC/Bazzite, não o pipeline do Fedora
— nosso CI semanal reconstrói a imagem e o rollback do ostree cobre
regressão pontual; (2) com Secure Boot ligado, é preciso matricular a
chave do Universal Blue (MOK) uma única vez no primeiro boot —
`ujust enroll-secure-boot-key` no Bluefin; (3) ativar **somente após
testar a imagem em VM**.

**Estado na ISO (dez/2026): ATIVADO — é o kernel padrão.** O usuário
decidiu que o OGC entre na ISO por padrão, no lugar do kernel stock.
O `files/scripts/04-ogc-kernel.sh` implementa a troca espelhando o
`build_files/bazzite/03-install-kernel-akmods.sh` do Bazzite: baixa a
camada da imagem `ghcr.io/ublue-os/akmods:ogc-45-x86_64` (tag
flutuante = último kernel OGC do F45) pela API do registry OCI
(python3, sem podman/skopeo no build), shima os gatilhos de kernel,
remove o kernel stock (--nodeps), instala os RPMs do OGC + kmods
(xone e ryzen_smu) da MESMA tag, regenera o initramfs (dracut) e
limpa /boot (entradas regeradas no install/deploy — igual ao Bazzite).
O módulo akmods do BlueBuild saiu da receita por causa disso: os kmods
precisam sair da mesma tag do kernel OGC, não do kernel stock.
Bônus do kernel OGC: winesync/ntsync e tracking melhor de drivers;
a chave assinada reconhecida ajuda no EAC do Fortnite; e o
`kmod-ryzen_smu` pré-buildado (akmods-extra) destrava as funções SMU
do ryzenadj (TDP/fan curve do 15ALC6).
**Caveat Secure Boot:** matricular a chave Universal Blue via MOK no
primeiro boot (`sudo ujust enroll-secure-boot-key`).

## Pacotes do Bazzite adicionados (Grupo A aprovado)

Direto dos repos do Fedora 45 (conferido com `dnf list --available`):
`umu-launcher`, `vkbasalt`, `vulkan-tools`, `protontricks` (RPM),
`lsfg-vk` (requer Lossless Scaling pago), `mesa-vulkan-drivers-freeworld`,
`inputplumber` (serviço ligado em `systemd.yml`), `xone`, `tuned`,
`tuned-ppd`, `bees`, `duperemove` (instalados; os serviços de dedupe
precisam de arquivo de configuração próprio antes de ligar).
**Atualização dez/2026:** `ryzenadj` entrou (COPR shdwchn10) e o
`kmod-ryzen_smu` pré-buildado para o kernel OGC entra pelo
04-ogc-kernel.sh (akmods-extra). `latencyflex` chegou a entrar a pedido
do usuário (COPR `kylegospo/LatencyFleX`, único com build p/ F45), mas
saiu na sequência por decisão dele — **seguir o padrão Bazzite**, que o
removeu na 43 (projeto EOL upstream, substituído pelo AMD Anti-Lag).
`obs-vkcapture` segue FORA (COPR bazzite-org sem build p/ F45 e não
pedido).
Não aplicável ao Ideapad (handheld/tela): SteamOS-Manager,
OpenGamepadUI, PowerStation, Gaming Mode, HDR/VRR, ROCm.

**Mesa:** 3D/games idênticos ao Bazzite 45 (mesa da base Fedora 45 — o
Bazzite não troca o Mesa). Os **drivers de codec são freeworld SEMPRE**
(decisão do usuário, dez/2026): `mesa-vulkan-drivers-freeworld` +
`mesa-va-drivers-freeworld` do rpmfusion-free adicionam H.264/HEVC
decode+encode (o padrão Fedora só traz VP9/AV1/JPEG). Como o freeworld
conflicts com o driver da base e exige versão exata do mesa-filesystem
(rpmfusion defasa: 26.2.x vs 26.3.x da base), a instalação sai do
packages.yml e vai pro `files/scripts/15-mesa-freeworld.sh`: caminho
forçado (`rpm --nodeps`) enquanto houver defasagem — ICD Vulkan 26.2.x
convivendo com mesa-libs 26.3.x (o ICD é semiautônomo) — e swap limpo
automático quando o rpmfusion empatar a versão. i686 (Steam 32-bit) só
é removido se o freeworld i686 existir.

## 5. Pacotes essenciais adicionados/garantidos

Estes estavam faltando no seu Fedora local (análise anterior) e agora
estão no `install:` de `packages.yml` (alguns já vêm do Bluefin — ficam
na lista para garantir mesmo se a base mudar um dia):

`bootc`, `containerd`, `gnome-system-monitor`, `papers` (+ thumbnailer,
previewer, nautilus), `btop`, `nano`, `lm_sensors`, `nvtop`, `powertop`,
`fzf`, `just`, `rclone`, `restic`, `wireguard-tools`, `smartmontools`,
`intel-vaapi-driver`, `intel-media-driver`

---

## 6. Sugestões restantes — para você confirmar depois

Nada aqui foi removido ainda. Se concordar, é só mover o nome para
`lists/removals.txt` **e** para o array no `02-removals.sh` (ou
descomentar no `remove:` de `packages.yml`).

### Provavelmente você não usa (apps)

| Pacote | O que é | Por que sugerimos |
|---|---|---|
| `gnome-tour` | Tour de boas-vindas | Só serve no primeiro uso |

### Nicho (só remova se tiver certeza)

`bcache-tools` (cache de disco antigo), `cryfs`/`fuse-encfs`
(criptografia de pastas legada), `davfs2` (WebDAV), `usbip` (USB pela
rede), `waypipe` (repassar tela), `evtest` (testar teclado/mouse),
`foo2zjs` e `printer-driver-brlaser` (drivers de impressoras
específicas — só remova se não tiver uma delas).

## 7. NÃO remova (quebraria o sistema ou a ISO)

| Pacote | Por quê |
|---|---|
| `gnome-system-monitor` | Confirmado: sua extensão depende dele. Só fica oculto |
| `intel-vaapi-driver`, `intel-media-driver` | Epic/Fortnite — mesmo com GPU AMD |
| Pacotes de Active Directory (seção 3) | Decisão sua: manter |
| `document-scanner`, `gnome-calendar/weather/clocks`, `deja-dup` | Decisão sua: manter |
| `bootc` | É o que gerencia a imagem imutável/ISO |
| `kernel-modules-extra` | Traz módulos como o do seu Ideapad (`ideapad_laptop`) |
| `NetworkManager`, `ModemManager`, `fwupd` | Rede, modem e firmware |
| `pipewire`, `wireplumber`, `alsa-utils` | Áudio do sistema |
| `xdg-desktop-portal` / `-gnome` | Sem ele, flatpak não abre câmera/arquivos direito |
| `selinux-policy-targeted`, `cups-filters` | Segurança e impressão base |
| `adwaita-icon-theme`, `adw-gtk3-theme` | Tema/ícones do GNOME |
