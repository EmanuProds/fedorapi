#!/usr/bin/env bash
# mesa-freeworld: drivers Vulkan/VAAPI com os codecs H.264/HEVC (decisão
# do usuário, dez/2026: manter os drivers freeworld SEMPRE, mesmo com a
# versão do rpmfusion defasada vs a base — hoje: mesa 26.3.x na base
# Fedora 45 vs 26.2.x no rpmfusion-free).
#
# Por que não está no packages.yml: o mesa-vulkan-drivers-freeworld
# CONFLICTA com o mesa-vulkan-drivers da base e Requires
# mesa-filesystem = versão EXATA — com as versões desencontradas o
# depsolve do dnf falha (foi o que aconteceu na primeira tentativa). O
# repo rpmfusion-free já vem habilitado pelo módulo (nonfree: rpmfusion
# instala os dois release packages), então os RPMs estão acessíveis.
#
# Dois caminhos:
#   A) swap limpo (dnf swap) — quando o rpmfusion empatar a versão da
#      base (aí tudo resolve com deps corretas, sem truque);
#   B) caminho forçado (o que roda enquanto houver defasagem) — baixa os
#      RPMs (x86_64 + i686), remove os drivers da base com --nodeps e
#      instala os freeworld com --nodeps: tolera a defasagem de versão
#      (o ICD Vulkan é semiautônomo em relação às mesa-libs; o
#      mesa-filesystem fica na versão da base).
#
# O i686 só é removido da base quando o freeworld i686 foi baixado
# (Steam/Proton 32-bit precisam de driver Vulkan de 32 bits).
#
# FAIL-SOFT: se o rpmfusion não tiver os pacotes, a ISO segue com o mesa
# da base (WARN alto no log).

set -uo pipefail

echo "=== fedorapi mesa-freeworld (codecs H.264/HEVC) ==="

BASE_VK="mesa-vulkan-drivers"
BASE_VA="mesa-va-drivers"
FW_VK="mesa-vulkan-drivers-freeworld"
FW_VA="mesa-va-drivers-freeworld"
ICD="/usr/share/vulkan/icd.d/radeon_icd.x86_64.json"

# --- Caminho A: swap limpo (só quando as versões empatam) ------------------
a_ok=1
if dnf -y swap "$BASE_VK" "$FW_VK" >/dev/null 2>&1; then
  # i686 (Steam/Proton 32-bit): swap também, se presente
  if rpm -q "${BASE_VK}.i686" >/dev/null 2>&1; then
    dnf -y swap "${BASE_VK}.i686" "${FW_VK}.i686" >/dev/null 2>&1 || true
  fi
  if dnf -y install "$FW_VA" >/dev/null 2>&1 \
     || rpm -q "$FW_VA" >/dev/null 2>&1; then
    a_ok=0
  fi
fi

if [ "$a_ok" = 0 ] && [ -f "$ICD" ]; then
  echo "mesa freeworld: swap limpo OK ($FW_VK $(rpm -q --queryformat '%{VERSION}-%{RELEASE}' "$FW_VK" 2>/dev/null || echo '?'))"
  exit 0
fi

# --- Caminho B: forçado (defasagem de versão) -------------------------------
echo "-- swap limpo indisponível (defasagem?) — instalação forçada"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# baixa x86_64 + i686 (o que o rpmfusion tiver)
dnf -y download "$FW_VK" "$FW_VA" --destdir="$TMP" >/dev/null 2>&1 || true
dnf -y download --forcearch=i686 "${FW_VK}.i686" "${FW_VA}.i686" --destdir="$TMP" >/dev/null 2>&1 || true

shopt -s nullglob
RPMS=("$TMP"/*.rpm)
shopt -u nullglob

has_rpm() { ls "$TMP"/$1*.rpm >/dev/null 2>&1; }
VK_X86=0; VK_I686=0; VA_X86=0; VA_I686=0
has_rpm "${FW_VK}-*.x86_64" && VK_X86=1
has_rpm "${FW_VK}-*.i686"   && VK_I686=1
has_rpm "${FW_VA}-*.x86_64" && VA_X86=1
has_rpm "${FW_VA}-*.i686"   && VA_I686=1

if [ $((VK_X86 + VK_I686 + VA_X86 + VA_I686)) -eq 0 ]; then
  echo "WARN: rpmfusion-free sem os pacotes freeworld — ISO segue com o mesa da base" >&2
  exit 0
fi

# remove os drivers da base SÓ quando o freeworld correspondente veio
# (manter o i686 da base se o fw i686 não existir — Steam 32-bit)
[ "$VK_X86" = 1 ] && { rpm -q "$BASE_VK" >/dev/null 2>&1 && rpm -e --nodeps "$BASE_VK" || true; }
[ "$VK_I686" = 1 ] && { rpm -q "${BASE_VK}.i686" >/dev/null 2>&1 && rpm -e --nodeps "${BASE_VK}.i686" || true; }
[ "$VA_X86" = 1 ] && { rpm -q "$BASE_VA" >/dev/null 2>&1 && rpm -e --nodeps "$BASE_VA" || true; }
[ "$VA_I686" = 1 ] && { rpm -q "${BASE_VA}.i686" >/dev/null 2>&1 && rpm -e --nodeps "${BASE_VA}.i686" || true; }

# instala os freeworld (nodeps: ignora o Require de versão exata do
# mesa-filesystem — é ISSO que permite "mesmo defasado")
if ! rpm -Uvh --nodeps --force "${RPMS[@]}" >"$TMP/rpm.log" 2>&1; then
  echo "WARN: rpm forçado falhou — ISO segue sem freeworld; log:" >&2
  cat "$TMP/rpm.log" >&2
  exit 0
fi

if [ -f "$ICD" ]; then
  echo "mesa freeworld: ativo ($FW_VK $(rpm -q --queryformat '%{VERSION}' "$FW_VK" 2>/dev/null || echo '?'), mesa-filesystem da base: $(rpm -q --queryformat '%{VERSION}' mesa-filesystem 2>/dev/null || echo '?'))"
else
  echo "WARN: ICD radeon não encontrado após a instalação forçada" >&2
fi
exit 0