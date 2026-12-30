#!/bin/bash
# Hace una memoria USB con Ventoy y la ISO adentro, como la que arma
# Ventoy2Disk.sh, pero en un archivo y sin ser root.
#
# Uso: ventoy.sh CARPETA_DE_VENTOY ISO DISCO
#      CARPETA_DE_VENTOY: la que trae ventoy-X.Y.Z-linux.tar.gz
# Necesita: mtools dosfstools fdisk xz-utils
#
# La partición de los archivos es FAT32 y no exFAT, que solo se llena
# montándola. A Ventoy le da igual: le dice a Linux en qué sectores del
# disco está la ISO.
set -euo pipefail
V=$1 ISO=$2 DISCO=$3

# En sectores: primero los archivos y al final la partición de Ventoy, que
# siempre mide 32 MiB.
DATOS=$((($(stat -c %s "$ISO") / 1048576 + 100) * 2048))
FINAL=$((2048 + DATOS))
rm -f "$DISCO"
truncate -s $(((FINAL + 65536) * 512)) "$DISCO"
sfdisk -q "$DISCO" <<FIN
label: dos
start=2048, size=$DATOS, type=7, bootable
start=$FINAL, size=65536, type=ef
FIN
al_disco() { # BYTE
	dd of="$DISCO" bs=1M oflag=seek_bytes seek="$1" conv=notrunc iflag=fullblock status=none
}
head -c 440 "$V/boot/boot.img" | al_disco 0
xzcat "$V/boot/core.img.xz" | al_disco 512
xzcat "$V/ventoy/ventoy.disk.img.xz" | al_disco $((FINAL * 512))
# Los dos números con los que reconoce de qué disco arrancó.
head -c 16 /dev/urandom | al_disco 384
head -c 4 /dev/urandom | al_disco 440

mkfs.vfat -F 32 -n Ventoy --offset 2048 "$DISCO" $((DATOS / 2)) > /dev/null
MTOOLS_SKIP_CHECK=1 mcopy -i "$DISCO@@1M" "$ISO" ::/pulso.iso
