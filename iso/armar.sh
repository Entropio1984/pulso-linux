#!/bin/bash
# Hace la ISO con un sistema ya instalado en una carpeta: lo comprime, le
# pone el menú y la deja lista para arrancar en BIOS y en UEFI, como DVD o
# como memoria USB. El sistema lo prepara construir.sh, en el contenedor de
# Void; esto no usa nada de Void, y se puede ensayar en otra parte.
#
# Uso: armar.sh RAIZ KERNEL INITRD ISO
#
# Necesita: squashfs-tools xorriso mtools dosfstools, y GRUB para BIOS,
# UEFI de 64 y UEFI de 32 bits (hay equipos de 64 bits con UEFI de 32).
#
# El menú es GRUB en los dos casos, y no isolinux en BIOS: un solo menú, que
# se escribe y se prueba una vez, y si arranca la ISO también arranca lo que
# se instale, que usa el mismo.
set -euo pipefail

RAIZ=$1 KERNEL=$2 INITRD=$3 ISO=$4
AQUI=$(cd "$(dirname "$0")" && pwd)
GRUB=${GRUB:-/usr/lib/grub}
MEMTEST=${MEMTEST:-/boot/memtest86+}      # carpeta con memtest.bin y memtest.efi
NIVEL=${NIVEL:-19}                        # de zstd

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
D=$T/iso
mkdir -p "$D"/{LiveOS,EFI/BOOT,boot/grub/i386-pc}

# El sistema, directo en la SquashFS: void-mklive guarda adentro una imagen
# ext3, y así cada archivo pasa por dos sistemas de archivos.
mksquashfs "$RAIZ" "$D/LiveOS/squashfs.img" -noappend -no-progress -quiet \
	-comp zstd -Xcompression-level "$NIVEL" -b 256K
TAMANO=$(($(stat -c %s "$D/LiveOS/squashfs.img") / 1048576 + 1))
echo "sistema comprimido: $TAMANO MiB"

# "/boot/initrd" es de los nombres que Ventoy conoce.
cp "$KERNEL" "$D/boot/vmlinuz"
cp "$INITRD" "$D/boot/initrd"
cp "$MEMTEST"/memtest.{bin,efi} "$D/boot/"
chmod 644 "$D"/boot/*.* "$D"/boot/{vmlinuz,initrd}
# Para la entrada "Comprobar la memoria USB" del menú. Las rutas van desde
# la raíz de la ISO.
(cd "$D" && sha256sum LiveOS/squashfs.img boot/vmlinuz boot/initrd) |
	sed 's|  |  /|' > "$D/boot/sha256.txt"

# El menú. El tema es el del equipo instalado (pulso-grub).
mkdir -p "$D/boot/grub/themes"
cp -R "$RAIZ/usr/share/grub/themes/pulso" "$D/boot/grub/themes/"
sh "$AQUI/menu.sh" "$TAMANO" > "$D/boot/grub/grub.cfg"
echo 'configfile /boot/grub/grub.cfg' > "$D/boot/grub/loopback.cfg"

# GRUB busca el disco que tiene este archivo. El nombre sale del contenido,
# así que dos ISO distintas no se confunden.
ID=$(sha256sum "$D/LiveOS/squashfs.img" | cut -c 1-16)
echo "$ID" > "$D/boot/grub/$ID.id"
cat > "$T/inicio.cfg" <<FIN
set enable_progress_indicator=0
search --no-floppy --set=root --file /boot/grub/$ID.id
set prefix=(\$root)/boot/grub
FIN

# Todo lo que usa el menú va adentro de cada GRUB: una lectura larga en
# lugar de cuarenta cortas.
MODULOS="normal configfile search search_fs_file probe test echo read progress
 hashsum gcry_sha256
 iso9660 fat exfat ntfs ext2 part_msdos part_gpt loopback
 linux boot chain reboot halt sleep ls cat minicmd regexp
 gfxterm gfxterm_background gfxmenu font jpeg png"
imagen() { # FORMATO CARPETA SALIDA MODULO ...
	# shellcheck disable=SC2086 # una lista de palabras
	grub-mkimage -O "$1" -d "$GRUB/$2" -p /boot/grub -c "$T/inicio.cfg" -o "$3" $MODULOS "${@:4}"
}
imagen x86_64-efi x86_64-efi "$D/EFI/BOOT/BOOTX64.EFI" efi_gop efi_uga efifwsetup
imagen i386-efi i386-efi "$D/EFI/BOOT/BOOTIA32.EFI" efi_gop efi_uga efifwsetup
imagen i386-pc-eltorito i386-pc "$D/boot/grub/i386-pc/eltorito.img" biosdisk vbe vga
# Con Rufus en "modo ISO", el GRUB que pone él busca aquí los módulos.
cp "$GRUB"/i386-pc/*.{mod,lst} "$D/boot/grub/i386-pc/"

# La partición EFI, con las mismas dos imágenes. Los archivos sueltos son
# para cuando alguien copia el contenido de la ISO a una memoria FAT32.
efi=$(($(du -sk "$D/EFI" | cut -f1) + 512))
truncate -s "${efi}K" "$T/efi.img"
mkfs.vfat -n PULSO_EFI "$T/efi.img" > /dev/null
mcopy -s -i "$T/efi.img" "$D/EFI" ::/

# La disposición es la de las ISO de Ubuntu: arranca como DVD y, copiada
# tal cual, como memoria USB con MBR y GPT.
xorriso -as mkisofs -quiet -o "$ISO" -V PULSO_LIVE -iso-level 3 -R -J -joliet-long \
	-partition_offset 16 \
	--grub2-mbr "$GRUB/i386-pc/boot_hybrid.img" --mbr-force-bootable \
	-append_partition 2 0xef "$T/efi.img" -appended_part_as_gpt \
	-c /boot/boot.cat \
	-b /boot/grub/i386-pc/eltorito.img -no-emul-boot -boot-load-size 4 \
	-boot-info-table --grub2-boot-info \
	-eltorito-alt-boot -e --interval:appended_partition_2:all:: -no-emul-boot \
	"$D"
ls -lh "$ISO"
