#!/usr/bin/env bash
# Build do payload da ISO fedorapi — espelha o installer/ do Bazzite
# (que por sua vez segue o contrato "Container-native ISO" v0.1.0):
# transforma a imagem publicada num payload bootável (live squashfs +
# anaconda-live + kickstart bootc) consumido pelo titanoboa.
#
# O que o payload adiciona sobre a imagem publicada:
#   1. A imagem LIMPA no storage de containers (o anaconda instala DELA
#      via kickstart — os tweaks de live abaixo NÃO vão pro disco).
#   2. dracut-live + initramfs com dmsquash-live (boot do squashfs).
#   3. livesys-scripts (sessão live GNOME) + anaconda-live (instalador).
#   4. Binários EFI (shim/mmx64/gcdx64) em /boot/efi/EFI + módulos
#      grub i386-pc (o titanoboa monta a cadeia de boot a partir daí).
#   5. iso.yaml (label + entradas grub) e a chave Secure Boot da ublue.
#   6. Kickstart: bootc source/target + matrícula MOK automática
#      (senha pública universalblue) no %post da instalação.
#   7. Tweaks de live: tmpfs maior p/ /var/tmp (ostree precisa),
#      /var/lib/flatpak read-only, uupd desligado, steam fora do live
#      (economia de espaço; o sistema instalado vem da imagem limpa).

set -exo pipefail

BASE_IMAGE=${BASE_IMAGE:?}
INSTALL_IMAGE_PAYLOAD=${INSTALL_IMAGE_PAYLOAD:?}

# bwrap (usado pelo anaconda/live) escreve em /proc/sys/user/max_user_namespaces
mount -o remount,rw /proc/sys 2>/dev/null || true

# O container de build pode não ter /var/tmp (a base Bluefin não o cria
# fora do boot — systemd-tmpfiles só roda em sistema iniciado); o podman
# interno precisa dele p/ diretórios temporários no pull. Idem o alvo do
# symlink /root (o Bazzite faz o mesmo).
mkdir -p /var/tmp && chmod 1777 /var/tmp
mkdir -p "$(realpath /root 2>/dev/null || echo /root)"

# --- 1. Imagem limpa no storage (vai pro squashfs; é o alvo do bootc) ----
podman pull "$INSTALL_IMAGE_PAYLOAD"

# --- 2. Ferramentas do live ISO -------------------------------------------
dnf -y install \
  dracut-live \
  livesys-scripts \
  anaconda-live \
  shim-x64 grub2-efi-x64 grub2-efi-x64-cdboot grub2-pc \
  libblockdev-btrfs libblockdev-lvm libblockdev-dm udisks2-btrfs \
  gparted

# --- 2b. Logo do instalador (sem Bluefin) ----------------------------------
# O welcome/anaconda usa a logo da distro em /usr/share/pixmaps
# (distro-logo) e do sidebar em /usr/share/anaconda/pixmaps — na payload
# vinha o logo Bluefin (dinossauro, herdado da imagem base). Substitui
# pelos assets FedoraPI embarcados neste diretório (installer/).
for alvo in /usr/share/pixmaps/distro-logo.png \
            /usr/share/anaconda/pixmaps/sidebar-logo.png \
            /usr/share/anaconda/pixmaps/product-logo.png; do
  if [ -f "$alvo" ] && [ -f /src/fedorapi-logo.png ]; then
    cp /src/fedorapi-logo.png "$alvo"
    echo "logo do instalador: $alvo <- fedorapi-logo.png"
  fi
done
gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true

# --- 3. Initramfs com módulos live ----------------------------------------
# (o initramfs da imagem é "normal"; o live precisa do dmsquash-live
#  p/ montar o squashfs como root overlay)
KVER="$(rpm -q --queryformat '%{VERSION}-%{RELEASE}.%{ARCH}' kernel-core)"
DRACUT_NO_XATTR=1 dracut -v --force --reproducible --no-hostonly \
  --add "dmsquash-live dmsquash-live-autooverlay" \
  "/usr/lib/modules/${KVER}/initramfs.img" "${KVER}"

# --- 4. Sessão live GNOME --------------------------------------------------
sed -i "s/^livesys_session=.*/livesys_session=gnome/" /etc/sysconfig/livesys
systemctl enable livesys.service livesys-late.service

# --- 5. Binários EFI no lugar que o titanoboa espera ------------------------
# Os pacotes shim/grub2 instalam em /usr/lib/efi/*/*/EFI (convenção nova
# das imagens atômicas); o titanoboa espera em /boot/efi/EFI/$VENDOR.
mkdir -p /boot/efi
cp -av /usr/lib/efi/*/*/EFI /boot/efi/
# fallback de boot (mesmo passo do Bazzite; remover se quebrar bootloader)
cp -v /boot/efi/EFI/fedora/grubx64.efi /boot/efi/EFI/BOOT/fbx64.efi

# --- 6. iso.yaml -----------------------------------------------------------
mkdir -p /usr/lib/bootc-image-builder
cp /src/iso.yaml /usr/lib/bootc-image-builder/iso.yaml

# --- 7. Chave Secure Boot + kickstart do anaconda ---------------------------
mkdir -p /usr/share/ublue-os
curl -fsSL --retry 3 \
  -o /usr/share/ublue-os/sb_pubkey.der \
  https://github.com/ublue-os/akmods/raw/main/certs/public_key.der

# ref/tag da imagem limpa (o kickstart grava ELA no disco, não o live)
imageref="${INSTALL_IMAGE_PAYLOAD%:*}"
imagetag="${INSTALL_IMAGE_PAYLOAD##*:}"

# Cmdline do sistema instalado: o anaconda NÃO aplica o
# /etc/kernel/cmdline.d da imagem nas entradas BLS (provado no smoke:
# sistema instalado bootou sem rhgb nem params do Ideapad). Injeta TODOS
# os params via bootloader --append no kickstart abaixo.
CMDLINE_APPEND="$(sed -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$/d' /etc/kernel/cmdline.d/10-ideapad.conf | tr '\n' ' ' | sed 's/ *$//')"

cat <<EOF >> /usr/share/anaconda/interactive-defaults.ks

# --- fedorapi ISO: instalação via bootc da imagem limpa -------------------
%pre
mkdir -p /tmp/anaconda_custom_logs
%end

bootc --source-imgref=containers-storage:${imageref}:${imagetag} --target-imgref=${imageref}:${imagetag}
bootloader --append "${CMDLINE_APPEND}"

# SEM rootflags aqui (removido 21/12/2026): o workaround do Bazzite
# pressupunha raiz btrfs, mas o anaconda cria a raiz como XFS/LVM — com
# rootflags=compress=zstd:1 o dracut falhava ao montar o sysroot
# ([FAILED] Failed to mount sysroot.mount -> emergency mode; provado no
# smoke test, bootou ao remover a flag no GRUB). Não reintroduzir.

# Matrícula MOK da chave Universal Blue (kernel OGC + kmods xone/ryzen_smu).
# A confirmação final é a tela azul MokManager no próximo reboot (senha
# pública universalblue) — exigência do firmware, não dá para automatizar.
%post --erroronfail --nochroot --log=/tmp/anaconda_custom_logs/secureboot-enroll-key.log
set -oue pipefail
readonly ENROLLMENT_PASSWORD="universalblue"
readonly SECUREBOOT_KEY="/usr/share/ublue-os/sb_pubkey.der"

# Boot silencioso: o grub.cfg gerado pelo bootc vem com
# timeout_style=menu + timeout=1 (imprime "Booting ...") e NÃO lê
# /etc/default/grub. Esconde o menu no boot normal; o bloco
# menu_show_once (updates mostram o menu uma vez) continua intacto.
GRUB_CFG=""
for c in /mnt/sysimage/boot/grub2/grub.cfg; do
  [ -f "\$c" ] && GRUB_CFG="\$c" && break
done
if [ -n "\$GRUB_CFG" ]; then
  # /boot pode vir montado RO neste %post --nochroot no layout real
  # (particao /boot separada do autopart; na VM do smoke nao vinha).
  # sed -i cria o temporario no mesmo diretorio -> EROFS, e com
  # set -e + --erroronfail um tweak cosmetico abortava a instalacao
  # inteira apos o bootc ja ter gravado o sistema. Remonta RW e,
  # se o sed -i ainda falhar, edita via copia em /tmp + cat >
  # (truncate no inode existente, sem ./sedXXXX); nunca aborta:
  # sem o tweak o boot segue com o timeout=1 gerado pelo bootc.
  mount -o remount,rw /mnt/sysimage/boot 2>/dev/null || true
  mount -o remount,rw /mnt/sysimage 2>/dev/null || true
  if sed -i 's/^set timeout_style=menu/set timeout_style=hidden/; s/^set timeout=1\$/set timeout=0/' "\$GRUB_CFG" 2>/dev/null; then
    echo "grub silencioso aplicado: \$GRUB_CFG"
  else
    tmpcfg="\$(mktemp 2>/dev/null || echo /tmp/grub.cfg.\$\$)"
    if sed 's/^set timeout_style=menu/set timeout_style=hidden/; s/^set timeout=1\$/set timeout=0/' "\$GRUB_CFG" > "\$tmpcfg" \
       && cat "\$tmpcfg" > "\$GRUB_CFG" 2>/dev/null; then
      echo "grub silencioso aplicado (via tmp+cat): \$GRUB_CFG"
    else
      echo "AVISO: nao foi possivel editar \$GRUB_CFG (boot RO?) - seguindo com o timeout do bootc"
    fi
    rm -f "\$tmpcfg"
  fi

  # Measured boot p/ EAC Linux v2: sem `insmod tpm` o GRUB não mede
  # kernel/initrd/cmdline nos PCRs 8/9 e o Fortnite recusa subir
  # ("does not recognize a MOK enrolled") mesmo com a chave ublue
  # reconhecida matriculada — confirmado no hardware real 22/12/2026
  # (TPM presente, lockdown integrity, grub.cfg SEM insmod tpm).
  if ! grep -q '^insmod tpm' "\$GRUB_CFG"; then
    if sed -i '/^set timeout_style=/i insmod tpm' "\$GRUB_CFG" 2>/dev/null; then
      echo "grub measured boot: insmod tpm inserido"
    else
      tmpcfg2="\$(mktemp 2>/dev/null || echo /tmp/grub.cfg.tpm.\$\$)"
      if sed '/^set timeout_style=/i insmod tpm' "\$GRUB_CFG" > "\$tmpcfg2" \
         && cat "\$tmpcfg2" > "\$GRUB_CFG" 2>/dev/null; then
        echo "grub measured boot: insmod tpm inserido (via tmp+cat)"
      else
        echo "AVISO: nao foi possivel inserir insmod tpm em \$GRUB_CFG"
      fi
      rm -f "\$tmpcfg2"
    fi
  fi
fi

if [[ ! -d "/sys/firmware/efi" ]]; then
  echo "EFI mode not detected. Skipping key enrollment."
  exit 0
fi

if [[ ! -f "\$SECUREBOOT_KEY" ]]; then
  echo "Secure boot key not provided: \$SECUREBOOT_KEY"
  exit 0
fi

mokutil --timeout -1 || :
echo -e "\$ENROLLMENT_PASSWORD\n\$ENROLLMENT_PASSWORD" | mokutil --import "\$SECUREBOOT_KEY" || :
%end
EOF

# --- 8. Tweaks de live (NÃO chegam ao sistema instalado) --------------------
# o live não deve tentar se auto-atualizar
systemctl disable uupd.timer 2>/dev/null || true

# /var/tmp do live fica em /run (tmpfs pequeno); ostree/bootc precisa de
# espaço para descompactar durante o install — tmpfs maior via mount unit.
# 90% (não 50%): o bootc grava cada layer descomprimida num temporário em
# /var/tmp (GetRawBlob) — com 50% da RAM estourava ENOSPC numa VM de 6GB
# (21/12/2026, smoke test). tmpfs só aloca páginas conforme o uso, então
# o limite alto não reserva RAM: só evita o teto artificial.
rm -rf /var/tmp
mkdir -p /var/tmp
cat > /etc/systemd/system/var-tmp.mount <<'UNIT'
[Unit]
Description=Larger tmpfs for /var/tmp on live system

[Mount]
What=tmpfs
Where=/var/tmp
Type=tmpfs
Options=size=90%,nr_inodes=1m,x-systemd.graceful-option=usrquota

[Install]
WantedBy=local-fs.target
UNIT
systemctl enable var-tmp.mount

# flatpak read-only no live: evita taint dos arquivos ao instalar no disco
cat > /etc/systemd/system/var-lib-flatpak.mount <<'UNIT'
[Unit]
Description=/var/lib/flatpak read-only on live system

[Mount]
Type=none
What=/var/lib/flatpak
Where=/var/lib/flatpak
Options=bind,ro

[Install]
WantedBy=multi-user.target
UNIT
systemctl enable var-lib-flatpak.mount

# steam não é usado na sessão live (economia de ~2-4GB no ISO; o
# sistema instalado vem da imagem limpa, com steam)
dnf -y remove steam steam-devices || true

# o live nunca deve rodar rpm-ostree (imagem é bootc)
rm -f /usr/bin/rpm-ostree 2>/dev/null || true

# espaço: limpa cache do dnf
dnf clean all