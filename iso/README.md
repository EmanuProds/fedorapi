# fedorapi-iso

Imagem Fedora imutável (atomic/bootc) baseada no Bluefin Classic, customizada para:
- **Desenvolvimento**: Go, Python/uv, Podman, Distrobox, Docker, VS Code/Zed
- **Dia a dia**: GNOME, Firefox, Flatpaks, impressoras, compartilhamento
- **Games**: Steam, Gamescope, MangoHud, Wine, RetroDeck, PrismLauncher
- **Hardware**: Lenovo Ideapad 3 15ALC6 (Ryzen 5 5500U + Vega 7)

## Estrutura

```
iso/
├── .github/workflows/
│   ├── build.yml          # Build da imagem OCI (GHCR)
│   └── iso.yml            # Geração da ISO bootável
├── recipes/
│   ├── recipe.yml         # Receita principal BlueBuild
│   ├── packages.yml       # Pacotes RPM layered
│   ├── flatpaks.yml       # Flatpaks do sistema
│   └── systemd.yml        # Serviços systemd
├── files/
│   ├── scripts/           # Scripts de customização
│   ├── systemd/system/    # Units systemd customizados
│   ├── etc/dconf/         # Configurações GNOME
│   ├── etc/kernel/        # Kernel cmdline (Ideapad)
│   └── usr/share/         # Plymouth, GDM logo
├── Containerfile          # Gerado pelo BlueBuild
├── Justfile               # Atalhos de desenvolvimento
└── README.md
```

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

O GitHub Actions constrói a imagem diariamente às 04:00 UTC e publica no GHCR:
- `ghcr.io/EmanuProds/fedorapi:latest`
- `ghcr.io/EmanuProds/fedorapi:45`
- `ghcr.io/EmanuProds/fedorapi:stable`

A ISO é gerada automaticamente após o build ser bem-sucedido.

## Instalação

### Opção 1: ISO
1. Baixe a ISO mais recente da release
2. Grave em um pendrive (BalenaEtcher, Rufus, `dd`)
3. Boot e instale

### Opção 2: Rebase (a partir de Fedora Atomic existente)
```bash
sudo bootc switch ghcr.io/EmanuProds/fedorapi:stable
sudo systemctl reboot
```

## Personalizações

### Plymouth
Tema customizado em `files/usr/share/plymouth/themes/fedorapi/`
- Substitua `logo.png` e `background.png` pelo seu logo
- Edite `fedorapi.script` para animações

### GDM
Logo em `files/usr/share/pixmaps/fedora-gdm-logo.png`

### Kernel cmdline
Parâmetros para Ideapad 3 15ALC6 em `files/etc/kernel/cmdline.d/10-ideapad.conf`:
- `ideapad_laptop.allow_v4_dytc=Y` — habilita power profiles
- `msft0001:wakeup=disable` — previne freeze ao suspender

### dconf
Configurações GNOME em `files/etc/dconf/db/local.d/00-user-overrides.db`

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