#!/bin/bash
# El disco de un equipo que trae Windows, para F1-12: sus particiones, lo que
# mira os-prober para reconocerlo y unos archivos, para ver si después siguen
# enteros. Queda en pausa y no apagado, porque eso es lo que hace "Apagar"
# con el "Inicio rápido" que Windows trae encendido.
#
# Uso, como root:
#   windows.sh bios|uefi DISCO    lo hace en DISCO, un archivo de 24 GiB
#   windows.sh apagar DISCO       Windows se apaga del todo
# Necesita ntfs-3g, y para UEFI, dosfstools, mtools y grub-efi-amd64-bin.
set -euo pipefail
que=$1 disco=$2
c=$(mktemp -d) lazos=()
terminar() {
	! mountpoint -q "$c" || umount "$c"
	[ ${#lazos[@]} -eq 0 ] || losetup -d "${lazos[@]}"
	rm -rf "$c"
}
trap terminar EXIT

# Deja en LAZO la partición N, como un disco aparte.
abrir() { # N
	read -r inicio largo < <(partx -g -o START,SECTORS -n "$1" "$disco")
	lazo=$(losetup --show -f -o $((inicio * 512)) --sizelimit $((largo * 512)) "$disco")
	lazos+=("$lazo")
}
ntfs() { # N NOMBRE
	abrir "$1"
	mkntfs -Q -q -H 255 -S 63 -p "$inicio" -L "$2" "$lazo" > /dev/null
	mount -t ntfs-3g "$lazo" "$c"
}

if [ "$que" = apagar ]; then
	abrir 3
	mount -t ntfs-3g -o remove_hiberfile "$lazo" "$c"
	exit
fi

case $que in
	bios) sfdisk -q "$disco" <<- 'FIN' ;;
		label: dos
		size=100MiB, type=7, bootable
		size=500MiB, type=27
		type=7
	FIN
	uefi) sfdisk -q "$disco" <<- 'FIN' ;;
		label: gpt
		size=100MiB, type=U
		size=16MiB, type=E3C9E316-0B5C-4DB8-817D-F92DF00215AE
		size=23GiB, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
		type=DE94BBA4-06D1-4D40-A16A-BFD50179D6AC
	FIN
esac

# C:, con lo de cada uno.
ntfs 3 Windows
mkdir -p "$c"/Windows/System32 "$c"/Users/Ana/Documentos
cp /bin/bash "$c"/Windows/System32/ntoskrnl.exe
head -c 200M /dev/urandom > "$c"/Users/Ana/Documentos/fotos.zip
echo "Señal de que sigo aquí" > "$c"/Users/Ana/Documentos/canción.txt
(cd "$c" && find Windows Users -type f -exec sha256sum {} +) > "$c"/sumas.txt
{ printf hibr; head -c 1M /dev/zero; } > "$c"/hiberfil.sys
umount "$c"

# Lo que lo arranca.
bcd() { printf 'W\0i\0n\0d\0o\0w\0s\0 \0001\0000\0'; }
if [ "$que" = bios ]; then
	ntfs 1 Reservado
	mkdir "$c"/Boot
	echo > "$c"/bootmgr
	bcd > "$c"/Boot/BCD
	exit
fi
abrir 1
mkfs.fat -F 32 -n SYSTEM "$lazo" > /dev/null
# Dice lo mismo que el sector de arranque que pone mkntfs.
printf 'echo "This is not a bootable disk"\nsleep 1000\n' > "$c"/texto
grub-mkimage -O x86_64-efi -p / -c "$c"/texto -o "$c"/bootmgfw.efi echo sleep
bcd > "$c"/BCD
mmd -i "$lazo" ::EFI ::EFI/Boot ::EFI/Microsoft ::EFI/Microsoft/Boot
mcopy -i "$lazo" "$c"/bootmgfw.efi ::EFI/Boot/bootx64.efi
mcopy -i "$lazo" "$c"/bootmgfw.efi "$c"/BCD ::EFI/Microsoft/Boot
