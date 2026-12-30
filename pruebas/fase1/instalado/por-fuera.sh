#!/bin/bash
# Lo que anotó un equipo instalado que no quedó bien. Si no llega al
# escritorio, desde adentro no se le puede preguntar nada: esto abre su
# disco, ya apagado, sin cambiarle nada. Lo corre f1-10-qemu.py cuando algo
# falla.
#
# Uso, como root: por-fuera.sh DISCO [FRASE]
# Necesita cryptsetup, si el disco está cifrado.
set -u
disco=$1 frase=${2:-}
c=$(mktemp -d) lazos=() raiz=
terminar() {
	! mountpoint -q "$c" || umount "$c"
	[ ! -e /dev/mapper/por-fuera ] || cryptsetup close por-fuera
	[ ${#lazos[@]} -eq 0 ] || losetup -d "${lazos[@]}"
}
trap terminar EXIT

while read -r inicio largo; do
	lazo=$(losetup --show -r -f -o $((inicio * 512)) --sizelimit $((largo * 512)) "$disco")
	lazos+=("$lazo")
	case $(blkid -p -s TYPE -o value "$lazo") in
		crypto_LUKS)
			printf %s "$frase" | cryptsetup open --readonly --key-file - "$lazo" por-fuera &&
				raiz=/dev/mapper/por-fuera
			;;
		ext4) [ "$(blkid -p -s LABEL -o value "$lazo")" != pulso ] || raiz=$lazo ;;
	esac
done < <(partx -g -o START,SECTORS "$disco")
# noload: se apagó de golpe, y lo que quedó a medias no se puede terminar sin
# escribir en el disco.
if [ -z "$raiz" ] || ! mount -t ext4 -o ro,noload "$raiz" "$c"; then
	echo "El disco no tiene un Pulso instalado:"
	partx "$disco"
	exit
fi

(
	cd "$c" || exit
	echo "== El equipo instalado, por fuera =="
	stat -c '%A %U:%G %n' . etc tmp home/* var/lib/lightdm
	tail -n 40 var/log/lightdm/lightdm.log var/log/lightdm/*greeter*.log home/*/.xsession-errors var/log/pulso-install.log
	grep '(EE)' var/log/Xorg.0.log
	cat var/log/socklog/*/current | sort | tail -n 60
) 2>&1
