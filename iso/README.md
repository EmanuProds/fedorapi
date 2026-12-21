# fedorapi-iso

Imagem Fedora imutável (atomic/bootc) baseada no Bluefin Classic, customizada para:
- **Desenvolvimento**: Go (gopls), Python/uv, Podman, Distrobox, Docker, Zed, `gh`, `usage`
- **Dia a dia**: GNOME, Google Chrome (padrão, RPM oficial), Flatpaks, RustDesk, Sunshine, impressoras
- **Games**: Steam, Gamescope, MangoHud, Wine, RetroDeck, PrismLauncher, kernel OGC (Bazzite)
- **Hardware**: Lenovo Ideapad 3 15ALC6 (Ryzen 5 5500U + Vega 7)

## Estrutura

```
iso/
├── recipes/
│   ├── recipe.yml         # Receita principal BlueBuild
│   ├── packages.yml       # Pacotes RPM layered (+ COPRs/repos/chaves)
│   ├── flatpaks.yml       # Flatpaks do sistema
│   └── systemd.yml        # Serviços systemd
├── files/
│   ├── dnf/               # .repo vendorizados (terra, google-chrome)
│   ├── scripts/           # Scripts de customização (01-13)
│   ├── etc/dconf/         # Configurações GNOME
│   ├── etc/kernel/        # Kernel cmdline (Ideapad)
│   ├── etc/skel/          # Skeleton do usuário (skel: dconf, ghostty,
│   │                      #   mimeapps, autostart sunshine, unit user)
│   └── usr/               # Plymouth, GDM logo, vendor Go, units de user
├── Containerfile          # Gerado pelo BlueBuild
├── Justfile               # Atalhos de desenvolvimento
└── README.md
```

Os workflows de CI (`build.yml`, `iso.yml`) ficam na raiz do repo
(`.github/workflows/`), não em `iso/`.

## Build local

```bash
# Instalar BlueBuild CLI
curl -sL https://raw.githubusercontent.com/blue-build/cli/main/install.sh | bash

# Gerar Containerfile
just generate

# Build da imagem
just build

# Testar (requer sistema bootc)
just test
```

## CI/CD

O GitHub Actions (`build-imagem`) constrói a imagem diariamente às 04:00 UTC
e a cada push em `main`/`develop`, publicando no GHCR. Esquema de tags do
BlueBuild (conferido no registry):
- **branch default (`main`)**: tags **nuas** `stable`/`latest`/`45`,
  atualizadas a cada build da main — canal de produção
- demais branches (ex.: develop): prefixadas — `br-develop-stable-45`
- sempre também, por commit: `<sha>-stable-45`

### Geração da ISO (`gerar-iso`)

Pipeline **titanoboa** (o mesmo do Bazzite/Bluefin — o antigo isogenerator
anaconda foi arquivado sem tag F45). O workflow:
1. Monta o **payload** em `installer/` (Containerfile + build.sh): a imagem
   publicada + anaconda-live + initramfs com `dmsquash-live` + sessão live
   GNOME + binários EFI + `iso.yaml` + kickstart que instala a **imagem
   limpa** via `bootc --source-imgref=containers-storage:...` (os tweaks de
   live não vazam pro disco) + matrícula MOK da chave Universal Blue no
   `%post` (senha `universalblue`);
2. Converte o payload em ISO com `ublue-os/titanoboa` (pinado como no
   Bazzite);
3. Publica o artifact `fedorapi-iso` (ISO + sha256, retenção 30 dias).

Roda automaticamente após build verde (workflow na `main`) ou manual via
`workflow_dispatch` (input `image_tag` opcional).

## Instalação

### Opção 1: ISO (Ventoy ou pendrive)
1. Baixe o artifact `fedorapi-iso` do workflow `gerar-iso` mais recente
   (Actions → gerar-iso → Artifacts)
2. Grave no pendrive/Ventoy (ou use o artifact direto)
3. Boot e instale — o instalador é o **Anaconda padrão**: a instalação usa a
   imagem limpa do GHCR (requer internet)

**Secure Boot**: o ISO já deixa a matrícula da chave Universal Blue agendada
durante a instalação; no próximo reboot aparece a tela azul **MokManager** →
`Enroll MOK` → senha **`universalblue`** (único passo manual, exigência do
firmware). Sem isso o kernel OGC e os kmods (xone/ryzen_smu) não carregam com
SB ligado. Boot via **Ventoy com SB ligado** exige antes a chave do próprio
Ventoy matrícula (uma vez por máquina).

### Opção 2: Rebase (a partir de Fedora Atomic/bootc existente)
```bash
# produção (canal main):
sudo bootc switch ghcr.io/EmanuProds/fedorapi:stable
# ou canal develop (testa antes do merge):
sudo bootc switch ghcr.io/EmanuProds/fedorapi:br-develop-stable-45
sudo systemctl reboot
```
Depois, com Secure Boot ligado, matricule a chave uma única vez:
`sudo ujust enroll-secure-boot-key` (tela azul no reboot, senha
`universalblue`; o firstboot da imagem também deixa o pedido pronto).

## Personalizações

### Plymouth
Tema `fedorapi` em `files/usr/share/plymouth/themes/fedorapi/` — módulo
**two-step** (réplica do spinner stock da Fedora): spinner centralizado
(`.5/.5`) + wordmark Fedora como watermark (centro horizontal, 96%
vertical). O `watermark.png` é uma cópia de `fedora-gdm-logo.png` (o
mesmo do GDM); os frames de animação são copiados em tempo de build do
tema spinner stock (`plymouth-theme-spinner` em `packages.yml`) pelo
`01-customization.sh` — para trocar o watermark, substitua
`files/usr/share/pixmaps/fedora-gdm-logo.png`.

### GDM
Logo em `files/usr/share/pixmaps/fedora-gdm-logo.png`

### Kernel cmdline
Parâmetros para Ideapad 3 15ALC6 em `files/etc/kernel/cmdline.d/10-ideapad.conf`:
- `ideapad_laptop.allow_v4_dytc=Y` — habilita power profiles
- `msft0001:wakeup=disable` — previne freeze ao suspender

### dconf
Configurações GNOME em `files/etc/dconf/db/local.d/00-user-overrides.db`

### Kernel OGC (padrão)
A ISO troca o kernel stock pelo **OGC (Open Gaming Collective)** — o
mesmo kernel gaming do Bazzite (Fedora 45 + patches upstream-first,
assinado pela Universal Blue). Feito pelo `files/scripts/04-ogc-kernel.sh`,
que baixa os RPMs da imagem `ghcr.io/ublue-os/akmods:ogc-45-x86_64`
(tag flutuante = sempre o último kernel OGC) e instala kernel + kmods
(xone, ryzen_smu) da mesma tag. Bônus: winesync/ntsync e melhor tracking
de drivers; a chave assinada ajuda no EAC do Fortnite.

> **Secure Boot:** o kernel OGC e os kmods (xone/ryzen_smu) são assinados
> pela chave Universal Blue. Com SB ligado a matrícula é necessária **uma
> única vez** (vale para sempre, incluindo updates de imagem):
> 1. O firstboot (`fedorapi-firstboot.sh`) já deixa o pedido pronto
>    automaticamente (`mokutil --import` da chave da imagem) — o
>    instalador da ISO também tenta o estágio;
> 2. No **próximo reboot** aparece a tela azul **MokManager**:
>    `Enroll MOK` → `Continue` → `Yes` → senha pública **`universalblue`**
>    → `Reboot`. A confirmação na tela é sempre manual (exigência do
>    firmware).
>
> Alternativa manual a qualquer momento: `sudo ujust enroll-secure-boot-key`.
> Com SB **desligado** dá para instalar normalmente e matricular depois
> (MOK aceita matrícula com SB off) e só então ligar o SB na BIOS.
> Boot via **Ventoy com SB ligado** exige a chave do próprio Ventoy
> matrícula (ou instale com SB off e matricule depois).

### gtk-theme-sync + auto-adwaita-colors
- `files/scripts/11-gtk-theme-sync.sh` compila o binário Go vendorizado em
  `files/usr/lib/fedorapi/gtk-theme-sync/` (cópia de
  [EmanuProds/gtk-theme-sync](https://github.com/EmanuProds/gtk-theme-sync))
  e instala em `/usr/local/bin`. A unit de usuário
  (`files/usr/lib/systemd/user/`) é ativada via skel.
- O daemon segue o accent/color-scheme do GNOME: regrava o tema do Zed
  (zedwaita.json), o background dos temas Ghostty `gtk-theme-sync-*`,
  gtk-theme + settings.ini GTK3/4, copia temas GTK3 p/ Flatpak e troca o
  **icon-theme** para `Adwaita-<accent>`.
- `files/scripts/13-adwaita-colors.sh` instala as 10 variantes de ícones
  [dpejoh/Adwaita-Colors](https://github.com/dpejoh/Adwaita-Colors) (o
  pacote que a extensão celiopy/auto-adwaita-colors complementa — a
  extensão é redundante aqui, o gtk-theme-sync já faz o sync) e integra
  com o MoreWaita (RPM do COPR rivenirvana).

### Navegador padrão
Google Chrome como **RPM oficial** do repo do Google
(`google-chrome-stable`, repo vendorizado em `files/dnf/`). Padrão
definido via `files/etc/skel/.config/mimeapps.list`. Edge continua
flatpak.

### Sunshine
RPM do COPR oficial `lizardbyte/stable` + autostart via skel. Credenciais
definidas na web UI local (https://localhost:47990) no primeiro uso.

## Diferenças do fedorapi original

| Aspecto | fedorapi (script) | fedorapi-iso (imagem) |
|---------|-------------------|----------------------|
| Tipo | Pós-instalação mutável | Imagem imutável (bootc) |
| Pacotes | `dnf install` em runtime | Layered na imagem |
| Flatpaks | Instalados após boot | Pré-instalados na imagem |
| Snapper | Configurado | Não necessário (ostree rollback) |
| Atualizações | Manual | Automáticas (uupd) |
| Plymouth | Script pós-instalação | Tema na imagem |
| Kernel cmdline | `grubby` | Arquivo em `/etc/kernel/cmdline.d/` |

## Referências

- [BlueBuild](https://blue-build.org/)
- [Universal Blue](https://universal-blue.org/)
- [Bluefin](https://projectbluefin.io/)
- [bootc](https://github.com/bootc-dev/bootc/)