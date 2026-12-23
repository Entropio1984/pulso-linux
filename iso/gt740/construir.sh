#!/bin/bash
# Construye la ISO de prueba de la GT 740 (F0-14): linux-lts con el
# nvidia470 de Pulso ya compilado. Corre como root dentro del contenedor
# de Void (ci/en-void.sh), con los paquetes de nvidia470 ya compilados en
# salida/void-packages/hostdir (ci/xbps-src.sh nvidia470 o el artefacto
# paquetes-nvidia470).
#
# No es la ISO de Pulso: no instala nada. Ver iso/gt740/LEEME.md.
set -euo pipefail

RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=../../config.env
. "$RAIZ/config.env"
AQUI=$RAIZ/iso/gt740
NONFREE=$RAIZ/salida/void-packages/hostdir/binpkgs/nonfree
[ -e "$NONFREE/x86_64-repodata" ] || { echo "falta el nvidia470 compilado en $NONFREE" >&2; exit 1; }

SALIDA=$RAIZ/salida/iso-gt740
mkdir -p "$SALIDA"
ISO=$SALIDA/pulso-prueba-gt740-x86_64.iso

MK=/tmp/void-mklive
[ -d "$MK" ] || git clone -q https://github.com/void-linux/void-mklive "$MK"
git -C "$MK" checkout -q "$VOID_MKLIVE_REV"
# El menú de BIOS es propio (NVIDIA, VESA, nouveau, consola). En UEFI
# queda el de void-mklive, que arranca con NVIDIA.
cp "$AQUI/isolinux.cfg.in" "$MK/isolinux/isolinux.cfg.in"

mapfile -t PAQUETES < <(sed -e 's/#.*//' "$AQUI/paquetes.txt" | tr -s ' \t' '\n' | sed '/^$/d')

# Los archivos del repositorio son del usuario de la CI; en la live
# tienen que ser de root (void-mklive copia dueño y permisos).
INCLUIR=$(mktemp -d)
cp -a "$AQUI/incluir/." "$INCLUIR/"
mkdir -p "$INCLUIR/etc/lightdm"
echo xfce > "$INCLUIR/etc/lightdm/.session"
chown -R root:root "$INCLUIR"
find "$INCLUIR" -type d -exec chmod 755 {} +

cd "$MK"
# -r: el último va primero en la lista de xbps, así que nvidia470 sale del
#     repositorio de Pulso.
# -g linux-headers: dkms pide los encabezados del kernel principal, que
#     esta ISO no lleva; sin esto compilaría el módulo dos veces.
# console=tty0 al final: /dev/console es la pantalla (en el equipo real no
#     hay consola serie). La CI entra por ttyS0.
# ibt=off: el módulo cerrado no cumple IBT (F0-9).
XBPS_INSTALL_CMD="$RAIZ/ci/xbps-install-reintento.sh" ./mklive.sh \
	-a x86_64 \
	-v linux-lts \
	-r "$VOID_ESPEJO/current" \
	-r "$NONFREE" \
	-g linux-headers \
	-k la-latin1 \
	-l es_ES.UTF-8 \
	-s zstd \
	-i zstd \
	-T "Pulso Linux (prueba GT 740)" \
	-C "console=ttyS0,115200 console=tty0 ibt=off rd.driver.blacklist=nouveau" \
	-p "${PAQUETES[*]}" \
	-S "dbus lightdm NetworkManager chronyd socklog-unix nanoklogd" \
	-I "$INCLUIR" \
	-x "$AQUI/revisar-rootfs.sh" \
	-o "$ISO"
cd "$SALIDA"
sha256sum "${ISO##*/}" | tee "${ISO##*/}.sha256"
ls -l "$ISO"
