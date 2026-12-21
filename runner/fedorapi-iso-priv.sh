#!/usr/bin/env bash
# fedorapi-iso-priv.sh — wrapper privilegiado do pipeline de ISO (runner
# local fedorapi-notebook). INSTALAR (uma vez, ver runner/README.md):
#   sudo install -D -m 0755 -o root -g root runner/fedorapi-iso-priv.sh \
#     /usr/local/libexec/fedorapi-iso-priv.sh
#
# POR QUE ESTE SCRIPT EXISTE: o build da ISO exige root — o payload usa
# `podman build --cap-add sys_admin` (o build.sh monta filesystems
# internos) e o titanoboa roda `podman run --cap-add sys_admin` com a
# imagem vinda do storage do PODMAN ROOT (loop BTRFS bindado em
# /var/lib/containers/storage). Em vez de liberar sudo para uma bateria
# de binários, o sudoers permite SOMENTE este script (root-owned,
# subcomandos fixos): ver runner/fedorapi-iso.sudoers.
#
# ATENÇÃO: ao atualizar este arquivo no repo, REINSTALE
# (runner/install.sh) — a cópia em /usr/local/libexec é estática.
#
# Subcomandos:
#   mount-storage                        cria/monta o loop BTRFS 110G
#                                        (sparse) + bind no storage do
#                                        podman root. Self-healing: limpa
#                                        montagens/loops órfãos antes.
#   build-payload <tag> <workspace>      build do payload ISO (podman
#                                        root, cap sys_admin, TMPDIR no
#                                        loop p/ camadas comprimidas).
#   titanoboa <img> <outdir> <uid:gid>   converte o payload em ISO
#                                        (build_iso.sh vendored dentro de
#                                        container fedora); IMPRIME no
#                                        stdout só o caminho da ISO.
#   umount-storage                       desmonta, solta o loop e apaga
#                                        o .img (libera o disco). Idempotente.
#   status                               diagnósticos read-only.

set -euo pipefail

IMG_FILE=/mnt/podman-storage.img
MNT=/mnt/podman-storage
LOOP_FILE=/run/fedorapi-iso-loop
TITANOBOA_BUILD_ISO=/usr/local/libexec/fedorapi-titanoboa-build_iso.sh

cleanup_stale() {
  # Idempotente: limpa vestígios de runs interrompidos (reboot no meio
  # do build deixa mount/loop pendurados).
  if mountpoint -q /var/lib/containers/storage 2>/dev/null; then
    umount /var/lib/containers/storage 2>/dev/null || true
  fi
  if mountpoint -q "$MNT" 2>/dev/null; then
    umount "$MNT" 2>/dev/null || true
  fi
  if [ -f "$LOOP_FILE" ]; then
    local loop
    loop="$(cat "$LOOP_FILE" 2>/dev/null || true)"
    if [ -n "$loop" ] && [ -b "$loop" ]; then
      losetup -d "$loop" 2>/dev/null || true
    fi
    rm -f "$LOOP_FILE"
  fi
}

case "${1:-}" in
  mount-storage)
    cleanup_stale
    truncate -s 110G "$IMG_FILE"
    mkfs.btrfs -f -m single -d single "$IMG_FILE"
    # Reseta o storage do podman ROOT (na máquina do usuário deve estar
    # vazio — o podman do dia a dia é rootless; isto afeta só o
    # `sudo podman`). Mesma sequência do build_iso.yml do Bazzite.
    podman system reset --force
    systemctl stop podman.service || true
    LOOP="$(losetup --find --show --direct-io=on "$IMG_FILE")"
    mkdir -p "$MNT"
    mount -o compress-force=zstd:2,discard=async,noatime "$LOOP" "$MNT"
    mkdir -p "$MNT/storage" "$MNT/tmp"
    # O dir original do storage root precisa existir p/ o bind mount.
    mkdir -p /var/lib/containers/storage
    mount --bind "$MNT/storage" /var/lib/containers/storage
    echo "$LOOP" > "$LOOP_FILE"
    systemctl start podman.service || true
    ;;

  build-payload)
    TAG="${2:?uso: build-payload <tag> <workspace>}"
    WORKSPACE="${3:?uso: build-payload <tag> <workspace>}"
    # TMPDIR dentro do loop: camadas de build stageadas no BTRFS
    # (zstd:2) em vez de /var/tmp sem compressão no /.
    # --network=host: OBRIGATÓRIO no Fedora do usuário — o bridge do
    # podman ROOT + firewalld bloqueia o NAT/forwarding dos containers
    # (pull interno do build.sh timeoutava em ghcr.io; o pull externo,
    # na rede do host, funcionava). Nos runners hospedados da GitHub o
    # bridge funciona e a flag seria desnecessária.
    env TMPDIR="$MNT/tmp" podman build \
      --network=host \
      --cap-add sys_admin --security-opt label=disable \
      --build-arg BASE_IMAGE="ghcr.io/emanuprods/fedorapi:${TAG}" \
      --build-arg INSTALL_IMAGE_PAYLOAD="ghcr.io/emanuprods/fedorapi:${TAG}" \
      -t localhost/fedorapi-iso-payload:latest \
      "$WORKSPACE/installer/"
    ;;

  titanoboa)
    CTR_IMAGE="${2:?uso: titanoboa <img> <outdir> <uid:gid>}"
    OUTDIR="${3:?uso: titanoboa <img> <outdir> <uid:gid>}"
    UIDGID="${4:?uso: titanoboa <img> <outdir> <uid:gid>}"
    if [ ! -f "$TITANOBOA_BUILD_ISO" ]; then
      echo "ERROR: $TITANOBOA_BUILD_ISO ausente — rode runner/install.sh" >&2
      exit 1
    fi
    mkdir -p "$OUTDIR"
    # Uma ISO por vez no diretório de saída (evita acumular ~10GB/run).
    rm -f "$OUTDIR"/*.iso "$OUTDIR"/*-CHECKSUM
    {
      # Mesma invocação do main.sh do titanoboa (pin cb43b4bd): o
      # build_iso.sh roda DENTRO de um container fedora com o payload
      # montado em /rootfs e o diretório de saída em /output.
      # --network=host: o dnf install do build_iso.sh precisa de rede —
      # mesmo problema do bridge root + firewalld (ver build-payload).
      podman run --rm -i \
        --network=host \
        --cap-add sys_admin --security-opt label=disable \
        -v "$TITANOBOA_BUILD_ISO":/src/build_iso.sh:ro \
        --mount "type=image,source=${CTR_IMAGE},dst=/rootfs" \
        -v "$OUTDIR":/output \
        quay.io/fedora/fedora:latest /src/build_iso.sh
      ISO="$(realpath "$OUTDIR"/*.iso 2>/dev/null | head -1 || true)"
      if [ -z "$ISO" ]; then
        echo "ERROR: nenhuma .iso gerada em $OUTDIR" >&2
        exit 1
      fi
      chown "$UIDGID" "$ISO"
    } >&2
    echo "$ISO"
    ;;

  umount-storage)
    umount /var/lib/containers/storage 2>/dev/null || true
    umount "$MNT" 2>/dev/null || true
    if [ -f "$LOOP_FILE" ]; then
      LOOP="$(cat "$LOOP_FILE" 2>/dev/null || true)"
      if [ -n "$LOOP" ] && [ -b "$LOOP" ]; then
        losetup -d "$LOOP" 2>/dev/null || true
      fi
      rm -f "$LOOP_FILE"
    fi
    # Apaga o .img sparse (libera os ~30GB reais ocupados pelo build).
    rm -f "$IMG_FILE"
    systemctl start podman.service || true
    ;;

  status)
    echo "== mounts =="
    if mountpoint -q /var/lib/containers/storage 2>/dev/null; then
      echo "  /var/lib/containers/storage: MONTADO (loop ativo)"
    else
      echo "  /var/lib/containers/storage: livre"
    fi
    if mountpoint -q "$MNT" 2>/dev/null; then
      echo "  $MNT: MONTADO"
    else
      echo "  $MNT: livre"
    fi
    echo "== loops em $IMG_FILE =="
    losetup -j "$IMG_FILE" 2>/dev/null || echo "  (nenhum)"
    echo "== disco / =="
    df -h / | tail -1
    if [ -f "$IMG_FILE" ]; then
      du -sh "$IMG_FILE" 2>/dev/null || true
    fi
    ;;

  *)
    echo "uso: $0 {mount-storage|build-payload <tag> <workspace>|titanoboa <img> <outdir> <uid:gid>|umount-storage|status}" >&2
    exit 2
    ;;
esac