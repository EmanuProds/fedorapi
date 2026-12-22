# DEVELOP.md — contexto salvo do liveuser (22/12/2026)

> Escrito dentro da sessão live (pendrive Ventoy), antes do reboot que apaga
> o workspace. Estado no momento da escrita: sistema **ainda não bootado**
> após a instalação no disco real; Secure Boot **desligado**; próximo passo
> do usuário é o passo a passo de Secure Boot abaixo.

## Bug da instalação: `sed: Read-only file system` em `/boot/grub2`

### Sintoma

Instalação em máquina real (Ideapad, UEFI + Secure Boot desligado, pendrive
Ventoy, disco formatado antes, particionamento Automático igual ao smoke)
abortava no Anaconda:

```
Installation failed
There was an error running the kickstart script at line 1.
sed: couldn't open temporary file /mnt/sysimage/boot/grub2/sedbcWJDI: Read-only file system
```

Em VM (smoke test) instalava normal.

### Causa raiz (confirmada no disco real)

- O bloco do GRUB silencioso adicionado em `7b8024b` roda
  `sed -i` em `/mnt/sysimage/boot/grub2/grub.cfg` dentro de um
  `%post --erroronfail --nochroot` com `set -oue pipefail`.
- No layout real, o autopart cria `/boot` como partição ext4 separada
  (`nvme0n1p2`, 2 GiB) e ela chega ao `%post` **montada RO**
  (`/var/mnt/sysimage/boot ro`, raiz e ESP RW). `sed -i` cria o temporário
  no mesmo diretório → EROFS → `set -e` + `--erroronfail` abortam a
  instalação inteira por um tweak cosmético (`timeout_style=hidden`),
  **depois** que o bootc já tinha gravado o sistema.
- Layout real verificado: `p1` ESP vfat 600M RW, `p2` /boot ext4 2G RO no
  post, `p3` LVM (`fedora-root` 70G + `fedora-home` 166G, ext4) RW.
  Diferença provável p/ VM: smoke anterior ao commit do `sed` e/ou autopart
  da VM sem `/boot` separado montado RO.

### Salvamento feito no live (sem reinstalar)

O sistema já estava instalado (deployment ostree presente); faltava só o
tweak do GRUB e a matrícula MOK (irrelevante com Secure Boot desligado):

```bash
sudo mount -o remount,rw /var/mnt/sysimage/boot
sudo sed -i 's/^set timeout_style=menu/set timeout_style=hidden/; s/^set timeout=1$/set timeout=0/' \
  /var/mnt/sysimage/boot/grub2/grub.cfg
# grep confirmou: set timeout_style=hidden / set timeout=0
```

Armadilha de mount: `ls /var/mnt/sysimage/boot/efi/EFI/fedora` falha porque
essa view cai no bind-mount do `p2` (diretório `efi/` vazio, mesmo dev/inode
do `/boot`), escondendo a ESP. A ESP real foi conferida montando a partição
direto (`mount /dev/nvme0n1p1 /mnt/esp`, via `pkexec`): completa —
`EFI/fedora/{shimx64,grubx64,mmx64}.efi` + `shim.efi`, fallback
`EFI/BOOT/BOOTX64.EFI`, stub `grub.cfg` buscando
`BOOT_UUID=bf75d006-e752-4411-ad96-51a6dd4db191` (= UUID do `p2`),
`bootupd-state.json` com shim 16.1-7/grub 2.12-83.fc45,
`efibootmgr Boot0000 Fedora → \EFI\fedora\shimx64.efi` (partição 4610… =
`p1`, primeira no BootOrder) e BLS `loader.1/entries/ostree-1.conf`
(kernel `7.3.9-ogc2.1.fc45.x86_64`, `lockdown=integrity module.sig_enforce=1`).
Bateria estava a 2% no screenshot inicial; ligado o carregador foi a 100%.

### Correção permanente (neste commit, `installer/build.sh`)

No `%post` do kickstart, antes do `sed`:

1. `mount -o remount,rw /mnt/sysimage/boot` e `/mnt/sysimage` (`|| true`);
2. se `sed -i` ainda falhar, fallback: `sed` p/ arquivo em `/tmp` + `cat >`
   no `grub.cfg` (truncate no inode, sem `sedXXXXXX` no diretório RO);
3. se tudo falhar, só `echo AVISO` e segue — sem o tweak o boot continua
   com o `timeout=1` do bootc. Nunca aborta a instalação.

Verificado: `bash -n` do build e do `%post` extraído + simulação do bloco
nos casos "editável" e "diretório RO" (ambos aplicam, exit 0).

**Smoke futuro:** repetir com disco grande o bastante p/ o autopart criar
`/boot` separado; senão o bug volta a passar despercebido em VM pequena.
Pendente: gerar ISO nova via CI a partir desta `develop` corrigida.

## Secure Boot: enrolar a chave Universal Blue (MOK)

Quem assina: kernel OGC + kmods akmods (xone/ryzen_smu) com a chave
Universal Blue; senha pública do enrolamento: `universalblue`.
A matrícula do `%post` não rodou (abortou no `sed` antes do `mokutil`), e
`mokutil --import` **não funciona com Secure Boot desligado**.

Fatos verificados: `mokutil --sb-state` = disabled (agora);
`grub.cfg` principal **sem** `check_signatures=enforce` (boot com SB ligado
não deve travar na assinatura do kernel antes da matrícula); chave presente
no sistema instalado em `/etc/pki/akmods/certs/akmods-ublue.der`
(md5 `0c670c40127175bf4c1b8a2824356c44`, idêntica à `sb_pubkey.der` do live);
`iso/files/scripts/fedorapi-firstboot.sh` já roda
`mokutil --import /etc/pki/akmods/certs/akmods-ublue.der` com a senha
`universalblue` **se** o primeiro boot for com SB ligado — mas o script
toca `/var/lib/fedorapi-firstboot.done` de qualquer forma, então bootar o
instalado com SB desligado consome o firstboot sem enrolar (aí só manual).

### Passo a passo (ordem importa)

1. **Não** bootar o sistema instalado com SB desligado. Do live atual:
   desligar, **retirar o pendrive Ventoy** (Ventoy não boota com SB ligado
   sem a chave dele enrolada), BIOS/UEFI: `Secure Boot = Enabled`
   (modo Standard/Windows UEFI, não Custom), salvar, reiniciar.
2. Primeiro boot do instalado com SB ligado: login normal (shim/grub
   assinados pela CA Microsoft da firmware). O firstboot deixa o pedido
   pronto. Kmods akmods podem não carregar nesse boot (`module.sig_enforce`)
   — normal, sem erro fatal.
3. `systemctl reboot`.
4. Tela azul **MokManager** (pré-boot): `Enroll MOK` → `Continue` → `Yes` →
   digitar `universalblue` (campo mascarado, normal) → `Reboot`.
   Se a tela não aparecer, com SB ligado: 
   `sudo mokutil --import /etc/pki/akmods/certs/akmods-ublue.der`
   (senha `universalblue` 2×), `sudo reboot`, voltar a este passo.
5. Verificação pós-boot:
   ```bash
   mokutil --sb-state    # SecureBoot enabled
   mokutil --list-new    # vazio (nada pendente)
   journalctl -b -u fedorapi-firstboot.service
   lsmod | grep -E 'xone|ryzen'   # akmods devem carregar após o enroll
   ```

### Contingência (GRUB recusar o kernel: `invalid signature`)

BIOS com SB desligado → bootar o instalado (login) → religar SB → no boot,
segurar `Esc`/`Shift` p/ o menu GRUB (timeout está hidden/0), `e` na entrada
FedoraPI, inserir `set check_signatures=relax` antes da linha `linux`,
`Ctrl+X` (boot único), logar e enrolar manual (passo 4-alt) + reboot.

## Estado / próximos passos

- [ ] Usuário: BIOS SB on → boot instalado → MokManager → verificar (acima).
- [ ] Confirmar boot limpo no disco real e registrar aqui o resultado.
- [ ] CI: gerar ISO da `develop` corrigida e repetir smoke com `/boot`
      separado RO (disco grande) conferindo o log do `%post`.
- [ ] Se o boot real falhar: voltar pelo Ventoy — disco e edição do
      `grub.cfg` persistem em `nvme0n1p2`.
