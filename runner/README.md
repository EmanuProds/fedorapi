# Runner local — geração da ISO (fedorapi)

> **STATUS (21/12/2026): NÃO EM USO.** Os workflows (`build.yml` e
> `iso.yml`) voltaram ao runner **hospedado da GitHub** (ubuntu-latest)
> — o runner local continua registrado e ocioso (`~/actions-runner/`),
> e o wrapper permanece instalado na máquina. Este diretório fica
> documentado caso a geração local seja retomada.
>
> **Bug conhecido do 1º teste local (21/12):** o `build-payload` falhou
> com timeout do pull interno em ghcr.io — o **bridge do podman root +
> firewalld** do Fedora bloqueia o NAT/forwarding dos containers (o pull
> externo, na rede do host, funcionava). Correção já aplicada no repo:
> `--network=host` no `podman build` e no `podman run` do wrapper —
> **ainda não testada em build real**. Antes de retomar: re-dispatchar o
> `iso.yml` com `runs-on` local e validar.

A geração da ISO (`gerar-iso` / `iso.yml`) roda no runner **self-hosted
`fedorapi-notebook`** (este notebook). Diferente do build de imagem
(`build.yml`, que roda rootless), a ISO **exige root**: o payload é
buildado com `podman build --cap-add sys_admin` (o `installer/build.sh`
monta filesystems internos) e o titanoboa roda `podman run
--cap-add sys_admin` com a imagem vinda do storage do **podman root**
(loop BTRFS bindado em `/var/lib/containers/storage`).

## Segurança (política sem sudo)

Em vez de liberar sudo para uma bateria de binários, existe **uma única
entrada** em `/etc/sudoers.d/fedorapi-iso`:

```
emanuel ALL=(root) NOPASSWD: /usr/local/libexec/fedorapi-iso-priv.sh *
```

Ou seja: o sudo sem senha só executa o **wrapper**
`fedorapi-iso-priv.sh` — script **root-owned** (0755) com subcomandos
fixos (`mount-storage`, `build-payload`, `titanoboa`, `umount-storage`,
`status`). O workflow não consegue alterar o script (é root); ao
atualizá-lo no repo, é preciso **reinstalar** (abaixo).

## Instalação (uma vez, pede a senha uma única vez)

```bash
cd ~/Projects/Scripts/fedorapi
bash runner/install.sh
```

Instala:

| Arquivo | Permissão | Função |
|---|---|---|
| `/usr/local/libexec/fedorapi-iso-priv.sh` | 0755 root | wrapper privilegiado |
| `/usr/local/libexec/fedorapi-titanoboa-build_iso.sh` | 0440 root | `build_iso.sh` vendored do titanoboa (pin `cb43b4bd`) |
| `/etc/sudoers.d/fedorapi-iso` | 0440 root | a linha sudoers acima |

O `install.sh` roda `visudo -c` (valida sintaxe) e um `sudo -n ... status`
ao final (teste sem senha).

**Para desinstalar:**
```bash
sudo rm /usr/local/libexec/fedorapi-iso-priv.sh \
        /usr/local/libexec/fedorapi-titanoboa-build_iso.sh \
        /etc/sudoers.d/fedorapi-iso
```

## Como o pipeline roda

1. `mount-storage` — loop BTRFS **110G sparse** em `/mnt/podman-storage.img`
   (montado com `compress-force=zstd:2`), bind em
   `/var/lib/containers/storage`; reseta o storage do podman root
   (deve estar vazio — o podman do dia a dia é rootless). Self-healing:
   limpa montagens/loops órfãos de runs interrompidos.
2. `build-payload <tag> <workspace>` — build do payload
   (`installer/`) no podman root, com `TMPDIR` dentro do loop (camadas
   stageadas comprimidas em zstd em vez de `/var/tmp`).
3. `titanoboa <img> <outdir> <uid:gid>` — container `quay.io/fedora`
   rodando o `build_iso.sh` vendored: mksquashfs (zstd-19) do payload
   montado em `/rootfs` + kernel/initrd/grub/EFI + xorriso →
   `<outdir>/<label>.iso`. A ISO final fica em **`~/fedorapi-iso/`**
   (é de lá que você grava o Ventoy).
4. `umount-storage` (sempre no fim, `if: always()`) — desmonta, solta o
   loop e **apaga o .img** (libera os ~30GB reais).

## Disco

- Durante o build: ~30GB reais dentro do loop (sparse — o `truncate
  110G` não aloca) + ~10GB da ISO.
- O workflow **checa 45GB livres** antes (e faz `podman image prune -f`,
  removendo só imagens `<none>` do storage rootless — a base cacheada
  tagged permanece).
- A ISO (~10GB) fica em `~/fedorapi-iso/` até a próxima geração
  (o wrapper apaga a anterior antes de criar a nova).

## Troubleshooting

- `sudo -n /usr/local/libexec/fedorapi-iso-priv.sh status` — monta/loop/
  disco sem efeito colateral.
- Mount/loop pendurado após reboot: o `mount-storage` se autocura
  (cleanup_stale).
- O runner morre em reboot (processo de usuário): reative com
  `cd ~/actions-runner/fedorapi && ./run.sh`.
- Wrapper atualizado no repo mas build usando versão antiga: rode
  `bash runner/install.sh` de novo.

## Reverter para a GitHub (quando quiser)

No `iso.yml`: `runs-on: ubuntu-latest` + reinstalar o step de free-disk
e a ação `ublue-os/titanoboa` (ver histórico do arquivo) + desinstalar
os três arquivos acima.