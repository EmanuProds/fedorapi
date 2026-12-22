#!/usr/bin/env bash
# Kernel OGC (Open Gaming Collective) como PADRAO da ISO, no lugar do
# kernel stock da base Bluefin — decisão do usuário (dez/2026).
#
# Mesma fonte do Bazzite: RPMs assinados pela Universal Blue na imagem
# ghcr.io/ublue-os/akmods, tag flutuante ogc-45-x86_64 (sempre aponta
# para o último kernel OGC buildado para o Fedora 45 — hoje 7.3.x-ogc).
# O akmods-extra traz os kmods extras (ryzen_smu p/ TDP/fan curve do
# Ideapad 15ALC6) para a MESMA versão de kernel.
#
# O método espelha o build_files/bazzite/03-install-kernel-akmods.sh:
#   1. Baixa a camada da imagem pela API do registry OCI (python3 — o
#      build não depende de podman/skopeo) e extrai kernel-rpms/ e rpms/.
#   2. Shim dos gatilhos de kernel (rpm-ostree/dracut): dentro do
#      container de build eles não podem rodar de verdade; o initramfs
#      é gerado no passo 5.
#   3. Remove os pacotes kernel stock (--nodeps) e /usr/lib/modules.
#   4. Instala os RPMs do kernel OGC + kmods (xone; ryzen_smu quando a
#      versão casar — este último soft).
#   5. Restaura os gatilhos e gera o initramfs do kernel novo (dracut).
#   6. Limpa /boot: os artefatos do kernel stock ficam obsoletos; as
#      entradas do bootloader são regeradas no install/deploy da imagem
#      (o Bazzite faz exatamente o mesmo — limpa /boot na imagem).
#
# FAIL-HARD de propósito: kernel é componente crítico — se algo falhar,
# o build falha junto (imagem inválida não pode ser publicada). O único
# passo soft é o ryzen_smu (bônus).
#
# Secure Boot: o kernel OGC é assinado pela chave do Universal Blue. Com
# Secure Boot ligado, matricule a chave uma única vez no primeiro boot:
#   sudo ujust enroll-secure-boot-key
# Sem isso o firmware recusa o kernel (não boota).

set -euo pipefail

AKMODS_REPO="ublue-os/akmods"
AKMODS_EXTRA_REPO="ublue-os/akmods-extra"
AKMODS_TAG="ogc-45-x86_64"

TMP="$(mktemp -d)"

SHIMMED=()
cleanup() {
  local p
  for p in "${SHIMMED[@]}"; do
    [ -f "$p.bak" ] && mv -f "$p.bak" "$p"
  done
  rm -rf "$TMP"
}
trap cleanup EXIT

echo "=== fedorapi kernel OGC (Open Gaming Collective) ==="

# --- 1. Baixar e extrair kernel-rpms + rpms da imagem OCI ---------------
# Cliente mínimo do registry (token anônimo de pull + manifest + blob).
# Só extraímos os prefixos que interessam; o resto da camada é ignorado.
fetch_image() { # fetch_image <repo> <destino>
  python3 - "$AKMODS_TAG" "$1" "$2" <<'PYEOF'
import json, os, sys, tarfile, urllib.request

tag, repo, dest = sys.argv[1], sys.argv[2], sys.argv[3]
base = "https://ghcr.io"

def open_url(url, accept=None, token=None):
    req = urllib.request.Request(url)
    if accept:
        req.add_header("Accept", accept)
    if token:
        req.add_header("Authorization", "Bearer " + token)
    return urllib.request.urlopen(req, timeout=60)

with open_url(f"{base}/token?scope=repository:{repo}:pull") as r:
    token = json.load(r)["token"]

accept = (
    "application/vnd.oci.image.index.v1+json,"
    "application/vnd.docker.distribution.manifest.list.v2+json,"
    "application/vnd.oci.image.manifest.v1+json,"
    "application/vnd.docker.distribution.manifest.v2+json"
)
with open_url(f"{base}/v2/{repo}/manifests/{tag}", accept, token) as r:
    manifest = json.load(r)

# index multi-arquitetura -> escolhe amd64 (a ISO é x86_64)
if "manifests" in manifest:
    amd64 = next(
        m for m in manifest["manifests"]
        if m.get("platform", {}).get("architecture") == "amd64"
    )
    with open_url(f"{base}/v2/{repo}/manifests/{amd64['digest']}", accept, token) as r:
        manifest = json.load(r)

os.makedirs(dest, exist_ok=True)
for layer in manifest["layers"]:
    media = layer.get("mediaType", "")
    mode = "r|gz" if "gzip" in media else ("r|zstd" if "zstd" in media else "r|")
    with open_url(f"{base}/v2/{repo}/blobs/{layer['digest']}", None, token) as r:
        with tarfile.open(fileobj=r, mode=mode) as tf:
            for member in tf:
                if member.name.startswith(("kernel-rpms/", "rpms/")):
                    tf.extract(member, dest, filter="tar")
PYEOF
  echo "imagem $1 ($AKMODS_TAG) extraída em $2"
}

fetch_image "$AKMODS_REPO" "$TMP/akmods"
fetch_image "$AKMODS_EXTRA_REPO" "$TMP/akmods-extra"

# --- 2. Shim dos gatilhos de kernel --------------------------------------
# (mesma técnica do Bazzite: os triggers não podem rodar no build)
for f in 05-rpmostree.install 50-dracut.install; do
  p="/usr/lib/kernel/install.d/$f"
  if [ -f "$p" ]; then
    mv "$p" "$p.bak"
    printf '#!/bin/sh\nexit 0\n' > "$p"
    chmod +x "$p"
    SHIMMED+=("$p")
  fi
done

# --- 3. Remover kernel stock ----------------------------------------------
echo "-- removendo kernel stock"
for pkg in kernel kernel-core kernel-modules kernel-modules-core \
           kernel-modules-extra kernel-tools-libs kernel-tools; do
  if rpm -q "$pkg" >/dev/null 2>&1; then
    # ATENÇÃO: `rpm --erase`/`rpm -e` — NUNCA `rpm -erase` (traco único):
    # o rpm parseia como cluster de curtas e o `-r` vira --root com o
    # nome do pacote como valor ("arguments to --root must begin with /")
    rpm -e --nodeps "$pkg"
  fi
done
rm -rf /usr/lib/modules

# --- 4. Instalar kernel OGC + kmods ----------------------------------------
echo "-- instalando kernel OGC ($AKMODS_TAG)"
KR="$TMP/akmods/kernel-rpms"
dnf -y install \
  "$KR"/kernel-[0-9]*.rpm \
  "$KR"/kernel-core-*.rpm \
  "$KR"/kernel-modules-*.rpm \
  "$KR"/kernel-devel-*.rpm
# (o glob kernel-devel-* pega também o kernel-devel-matched, igual ao
#  Bazzite — necessário p/ akmods compilados no futuro)

# install_kmods <padrão-do-nome> <dir...> — instala TODOS os RPMs cujo nome
# casa com o padrão (xone precisa do kmod + do kmod-common juntos).
install_kmods() { # <padrão> <dir...>
  local filter="$1"; shift
  local found=() d f
  for d in "$@"; do
    [ -d "$d" ] || continue
    for f in "$d"/*.rpm; do
      [ -f "$f" ] || continue
      case "$(basename "$f")" in
        *"$filter"*) found+=("$f") ;;
      esac
    done
  done
  if [ "${#found[@]}" -gt 0 ]; then
    dnf -y install "${found[@]}"
    echo "kmods instalados: ${found[*]##*/}"
    return 0
  fi
  return 1
}

# xone (controles Xbox sem fio) — mesma tag do kernel, versão garantida
install_kmods "xone" "$TMP/akmods/rpms/kmods" "$TMP/akmods/rpms/common" \
  || echo "WARN: kmod-xone não encontrado na imagem akmods" >&2

# kernel-tools/tools-libs: o erase acima remove o da base; reinstala o
# do repo do Fedora. O --exclude é essencial: NÃO existe kernel-tools
# buildado para o kernel OGC — se o pacote exigisse kernel-core de
# versão exata, o dnf traria o kernel STOCK de volta (matando o OGC).
# Com o exclude, a instalação falha e o WARN segue o jogo sem tocar no
# kernel. A verificação logo abaixo garante o que vier a acontecer.
dnf -y install kernel-tools \
  --exclude=kernel --exclude=kernel-core --exclude=kernel-modules \
  --exclude=kernel-modules-core --exclude=kernel-modules-extra \
  --exclude=kernel-devel --exclude=kernel-devel-matched --exclude=kernel-headers \
  || echo "WARN: kernel-tools não reinstalado (exclude protegeu o kernel OGC)" >&2

# garantia final: o kernel OGC deve ser o ÚNICO kernel-core instalado
for k in $(rpm -q --queryformat '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core | grep -v ogc || true); do
  echo "-- kernel stock reapareceu ($k) — removendo" >&2
  for p in kernel kernel-core kernel-modules kernel-modules-core \
           kernel-modules-extra kernel-devel kernel-devel-matched; do
    rpm -q "${p}-${k}" >/dev/null 2>&1 && rpm -e --nodeps "${p}-${k}" || true
  done
  rm -rf "/usr/lib/modules/${k}" 2>/dev/null || true
done

# ryzen_smu (TDP/fan curve do Ideapad) — do akmods-extra, apenas se a
# versão do kernel casar (as tags flutuantes podem defasar entre imagens).
# O pré-buildado ASSINADO (ublue kernel) fica em rpms/kmods/; rpms/extra/
# só traz fonte akmod (DKMS compila sem a chave ublue -> módulo rejeitado
# com module.sig_enforce=1: "Key was rejected by service", smoke 21/12).
KVER="$(rpm -q --queryformat '%{VERSION}-%{RELEASE}.%{ARCH}' kernel-core)"
SMU_RPM=""
for d in "$TMP/akmods-extra/rpms/kmods" "$TMP/akmods-extra/rpms/kmods-extra" "$TMP/akmods-extra/rpms/extra"; do
  [ -d "$d" ] || continue
  for f in "$d"/*ryzen_smu*.rpm; do
    [ -f "$f" ] || continue
    case "$(basename "$f")" in
      *"$KVER"*) SMU_RPM="$f" ;;
    esac
  done
done
if [ -n "$SMU_RPM" ]; then
  dnf -y install "$SMU_RPM" \
    && echo "kmod-ryzen_smu instalado (TDP/fan curve do Ideapad)"
else
  echo "NOTA: kmod-ryzen_smu sem build para $KVER — ryzenadj segue sem SMU"
fi

# --- 5. Restaurar gatilhos + initramfs -------------------------------------
for p in "${SHIMMED[@]}"; do
  [ -f "$p.bak" ] && mv -f "$p.bak" "$p"
done
SHIMMED=()

echo "-- gerando initramfs do kernel OGC"
DRACUT_NO_XATTR=1 dracut --no-hostonly --reproducible \
  -f "/usr/lib/modules/${KVER}/initramfs.img"
chmod 0600 "/usr/lib/modules/${KVER}/initramfs.img"

# --- 6. Limpar /boot (artefatos do kernel stock) ----------------------------
find /boot -mindepth 1 -delete 2>/dev/null || true

echo "kernel OGC instalado: $KVER"
echo "Secure Boot? Matricule a chave Universal Blue no primeiro boot:"
echo "  sudo ujust enroll-secure-boot-key"