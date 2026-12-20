#!/bin/bash
# F0-12: particionado manual (notas 2.4). El particionado manual de
# Calamares no se puede limitar del todo a ext4 (las opciones del .conf
# valen para "borrar el disco"; el manual ofrece todo lo que kpmcore sabe
# crear, y un grupo LVM que ya estaba en el disco se puede usar igual).
# Por eso la --post-copia mira qué quedó (instalacion/esquema.sh) y, si
# no es uno de los dos esquemas de la versión 1, desactiva el arranque de
# prueba de un kernel nuevo y avisa.
#
# Esta prueba arma cada esquema en discos de prueba (loop) y revisa lo
# que contesta esquema(). Las instalaciones completas (instalar.sh)
# revisan además que reconozca ext4 y ext4 + LUKS de verdad.
#
# Corre como root en un contenedor de Void preparado con
#   sh ci/preparar-void.sh bash cryptsetup lvm2 btrfs-progs e2fsprogs dosfstools util-linux
set -uo pipefail
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=comun.sh
. "$RAIZ/pruebas/fase0/comun.sh"
iniciar_prueba f0-12
# shellcheck source=instalacion/esquema.sh
. "$RAIZ/pruebas/fase0/instalacion/esquema.sh"

# Sin udev en el contenedor: LVM y device-mapper crean los nodos solos.
export DM_DISABLE_UDEV=1
LVMCONF='activation { udev_sync = 0 udev_rules = 0 } devices { use_devicesfile = 0 }'
VG=pulsof012
M=/run/f0-12
T=$(mktemp -d)
LOOPS=()

disco() { # TAMAÑO_MB: deja el loop nuevo en $D (sin subshell, para anotarlo)
	f=$T/disco-${#LOOPS[@]}.img
	truncate -s "${1}M" "$f"
	D=$(losetup -f --show "$f") || return 1
	LOOPS+=("$D")
}

luks() { # DISPOSITIVO NOMBRE: LUKS2 con una clave de prueba, rápido
	printf 'f0-12' | cryptsetup luksFormat --batch-mode --type luks2 \
		--pbkdf pbkdf2 --pbkdf-force-iterations 1000 --key-file=- "$1" &&
		printf 'f0-12' | cryptsetup open --key-file=- "$1" "$2"
}

desarmar() {
	for p in "$M/boot" "$M"; do mountpoint -q "$p" && umount "$p"; done
	vgchange --config "$LVMCONF" -an "$VG" >/dev/null 2>&1
	for d in /dev/mapper/f012-*; do [ -e "$d" ] && cryptsetup close "${d##*/}"; done
	vgremove --config "$LVMCONF" -ff -y "$VG" >/dev/null 2>&1
	for l in "${LOOPS[@]}"; do
		pvremove --config "$LVMCONF" -ff -y "$l" >/dev/null 2>&1
		losetup -d "$l" 2>/dev/null
	done
	LOOPS=()
	rm -f "$T"/disco-*.img
}
trap 'desarmar; rm -rf "$T"' EXIT

# caso NOMBRE ESPERADO (prefijo) -- se llama con el esquema ya montado en $M
caso() {
	obtenido=$(esquema "$M")
	case $obtenido in
	"$2"*) pasa "$1: $obtenido" ;;
	*) falla "$1: se esperaba '$2' y esquema() dice '$obtenido'" ;;
	esac
	desarmar
}

armado() { # NOMBRE -- avisa si no se pudo armar el caso
	dudosa "$1: no se pudo armar el caso en el contenedor (se salta)"
	desarmar
}

mkdir -p "$M"

# 1. ext4 sola (lo que crea "borrar el disco").
disco 300 && d=$D && mkfs.ext4 -q "$d" && mount "$d" "$M" &&
	caso "ext4 en una partición" "ext4" || armado "ext4"

# 2. ext4 en LUKS con /boot ext4 aparte (el otro esquema de la versión 1).
disco 300 && d=$D && disco 200 && b=$D && luks "$d" f012-raiz && mkfs.ext4 -q /dev/mapper/f012-raiz &&
	mkfs.ext4 -q "$b" && mount /dev/mapper/f012-raiz "$M" && mkdir -p "$M/boot" && mount "$b" "$M/boot" &&
	caso "ext4 en LUKS con /boot ext4 sin cifrar" "ext4+luks" || armado "ext4+luks"

# 3. Raíz cifrada sin /boot aparte (manual: GRUB tendría que abrir LUKS y
#    no podría escribir grubenv).
disco 300 && d=$D && luks "$d" f012-raiz && mkfs.ext4 -q /dev/mapper/f012-raiz && mount /dev/mapper/f012-raiz "$M" &&
	caso "raíz cifrada sin /boot aparte" "no-soportado" || armado "raíz cifrada sin /boot"

# 4. /boot cifrada aparte.
disco 300 && d=$D && disco 200 && b=$D && mkfs.ext4 -q "$d" && luks "$b" f012-boot && mkfs.ext4 -q /dev/mapper/f012-boot &&
	mount "$d" "$M" && mkdir -p "$M/boot" && mount /dev/mapper/f012-boot "$M/boot" &&
	caso "/boot cifrada" "no-soportado" || armado "/boot cifrada"

# 5. /boot en FAT32 (un error posible en el manual: /boot en vez de /boot/efi).
disco 300 && d=$D && disco 200 && b=$D && mkfs.ext4 -q "$d" && mkfs.fat -F 32 "$b" >/dev/null &&
	mount "$d" "$M" && mkdir -p "$M/boot" && mount "$b" "$M/boot" &&
	caso "/boot en FAT32" "no-soportado" || armado "/boot en FAT32"

# 6. Btrfs (si la live trae btrfs-progs, el manual lo ofrece).
disco 300 && d=$D && mkfs.btrfs -q "$d" && mount "$d" "$M" &&
	caso "raíz en Btrfs" "no-soportado" || armado "Btrfs"

# 7. ext4 en LVM (un grupo que ya estaba en el disco).
disco 300 && d=$D && pvcreate --config "$LVMCONF" -q -ff -y "$d" >/dev/null &&
	vgcreate --config "$LVMCONF" -q "$VG" "$d" >/dev/null &&
	lvcreate --config "$LVMCONF" -q -y -Wy -n raiz -l 100%FREE "$VG" >/dev/null &&
	mkfs.ext4 -q "/dev/$VG/raiz" && mount "/dev/$VG/raiz" "$M" &&
	caso "ext4 en LVM" "no-soportado: la raíz está en LVM" || armado "LVM"

# 8. ext4 en LUKS sobre LVM, con /boot ext4 (cifrado y LVM juntos).
disco 300 && d=$D && disco 200 && b=$D && pvcreate --config "$LVMCONF" -q -ff -y "$d" >/dev/null &&
	vgcreate --config "$LVMCONF" -q "$VG" "$d" >/dev/null &&
	lvcreate --config "$LVMCONF" -q -y -Wy -n cifrado -l 100%FREE "$VG" >/dev/null &&
	luks "/dev/$VG/cifrado" f012-raiz && mkfs.ext4 -q /dev/mapper/f012-raiz && mkfs.ext4 -q "$b" &&
	mount /dev/mapper/f012-raiz "$M" && mkdir -p "$M/boot" && mount "$b" "$M/boot" &&
	caso "LUKS sobre LVM con /boot ext4" "no-soportado: la raíz está en LVM" || armado "LUKS sobre LVM"

dato "esquema() mira el tipo de la raíz y de /boot (findmnt) y lo que las sostiene (lsblk -s): crypt, lvm, raid"
terminar_prueba
