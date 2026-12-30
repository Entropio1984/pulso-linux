#!/bin/bash
# Construye la ISO Ligera: instala el sistema en una carpeta, lo deja como
# tiene que arrancar en vivo y se lo pasa a armar.sh.
#
# No usa void-mklive, como la ISO de la fase 0: de lo que hace, casi todo lo
# trae ya pulso-live, y lo demás (el menú, la imagen ext3 adentro de la
# SquashFS, el usuario puesto en la imagen) había que cambiarlo.
#
# Corre como root en el contenedor de Void (ci/en-void.sh), preparado con
#   sh ci/preparar-void.sh bash util-linux python3 squashfs-tools xorriso \
#      mtools dosfstools grub memtest86+
#
# Uso: construir.sh CARPETA
#      (con los .xbps que compiló la CI, en cualquier subcarpeta)
# Deja en salida/iso la ISO con su sha256, y en salida/informe-iso lo que
# lee medir.py.
set -euo pipefail

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../ci/raiz.sh
. "$RAIZ/ci/raiz.sh"
SALIDA=$RAIZ/salida/iso
INFORME=$RAIZ/salida/informe-iso
ISO=$SALIDA/pulso-ligera-x86_64.iso
mkdir -p "$SALIDA" "$INFORME"

M=$(mktemp -d)
trap 'raiz_desmontar "$M" 2> /dev/null || true' EXIT
raiz_preparar "$M" "$1"
mapfile -t PROGRAMAS < <(sed 's/#.*//' "$RAIZ/iso/ligera.txt" | tr -s ' \t' '\n' | sed '/^$/d')
# Calamares no se nombra: entra como dependencia de pulso-live, y se va con él.
raiz_instalar "$M" base-system pulso-desktop-xfce pulso-live "${PROGRAMAS[@]}"

# --- Lo que no trae ningún paquete -----------------------------------------------
echo pulso > "$M/etc/hostname"
printf '127.0.1.1\t\tpulso\n' >> "$M/etc/hosts"
# Los idiomas del menú. El instalador hace el que se elija.
sed -E -i 's/^#((es_CO|es_ES|en_US|pt_BR)\.UTF-8)/\1/' "$M/etc/default/libc-locales"
chroot "$M" xbps-reconfigure -f glibc-locales > /dev/null
# La cuenta root queda cerrada, en la live y en el equipo instalado.
chroot "$M" passwd -l root > /dev/null
cat "$M"/usr/share/pulso/servicios/* | while read -r s; do
	ln -s "/etc/sv/$s" "$M/etc/runit/runsvdir/default/"
done
# Cada arranque y cada equipo instalado hacen su machine-id. Con el de la
# imagen, todos serían el mismo.
rm -f "$M/etc/machine-id" "$M/var/lib/dbus/machine-id"
mkdir -p "$M/var/lib/dbus"
ln -s /etc/machine-id "$M/var/lib/dbus/machine-id"

# --- El initramfs de la live -------------------------------------------------------
# Con el kernel principal. El de respaldo solo se instala.
SERIE=$(xbps-query -r "$M" -x linux | sed -nE 's/^linux([0-9]+\.[0-9]+)[^0-9.].*/\1/p')
K=$(basename "$M/usr/lib/modules/$SERIE".*)
echo "kernel de la ISO: $K; todos:" "$M"/usr/lib/modules/*
# -N, porque tiene que servir para cualquier equipo. Sin lo que la live no
# usa para arrancar: red, discos cifrados y RAID. Y sin los controladores de
# video con más firmware, que cargan apenas arranca el sistema: hasta
# entonces la pantalla es la que dejó el menú. Los de Intel y las Radeon
# anteriores a 2015 pesan poco y son los de casi todos los equipos viejos.
OMITIR="i18n hwdb network network-manager network-legacy connman kernel-network-modules
 qemu-net crypt crypt-loop crypt-gpg dmraid lvm mdraid multipath iscsi nbd nfs cifs fcoe nvmf resume"
chroot "$M" dracut --quiet --force --no-hostonly --add pulso-live \
	--omit "${OMITIR//$'\n'/}" --omit-drivers "nouveau amdgpu xe" \
	/boot/initrd-live "$K" 2>&1 | tee "$INFORME/dracut.txt"
chroot "$M" lsinitrd /boot/initrd-live > "$INFORME/initrd-lista.txt" 2>&1 || true
mv "$M/boot/initrd-live" "$INFORME/initrd"
cp "$M/boot/vmlinuz-$K" "$INFORME/vmlinuz"
for f in dmsquash-live-root pulso-avance themes/pulso/pulso.plymouth emergencia/falta.pt_BR; do
	grep -q "$f" "$INFORME/initrd-lista.txt" || { echo "Al initramfs de la ISO le falta $f" >&2; exit 1; }
done
# Los del equipo los hace el instalador, con lo que tenga ese equipo.
rm -f "$M"/boot/initramfs-*

# --- Lo que mide medir.py ------------------------------------------------------------
cp "$M"/var/db/xbps/pkgdb-*.plist "$INFORME/"
# Lo que se irá con pulso-live al terminar de instalar.
xbps-remove -n -R -r "$M" pulso-live < /dev/null > "$INFORME/se-va.txt"
# Cuánto agregaría LXQt, que entra en la fase 4 (#62).
raiz_costo "$M" lxqt nm-tray lximage-qt lxqt-archiver > "$INFORME/agregaria-LXQt.txt" || true

# --- Limpieza --------------------------------------------------------------------------
raiz_desmontar "$M"
trap - EXIT
# El índice de los repositorios se baja de nuevo antes de instalar algo.
rm -rf "$M"/var/db/xbps/http* "${M:?}"/{tmp,run}/* "$M/var/cache/xbps"
echo "::group::Lo que deja la instalación fuera de los paquetes"
find "$M"/{boot,root,home,var/log,var/tmp,var/cache} -xdev | sed "s|^$M||" || true
echo "::endgroup::"

# --- La ISO ------------------------------------------------------------------------------
# Memtest86+ va solo en la ISO: sale del contenedor. Trae un archivo para
# BIOS y otro para UEFI.
PRUEBA_RAM=$(mktemp -d)
xbps-query -f memtest86+ | tee "$INFORME/memtest86+.txt"
cp "$(sed -n '/\.efi$/{p;q}' "$INFORME/memtest86+.txt")" "$PRUEBA_RAM/memtest.efi"
cp "$(sed -nE '/\.efi$/d; /\.bin$|^\/boot\//{p;q}' "$INFORME/memtest86+.txt")" "$PRUEBA_RAM/memtest.bin"
GRUB=$M/usr/lib/grub MEMTEST=$PRUEBA_RAM \
	bash "$RAIZ/iso/armar.sh" "$M" "$INFORME/vmlinuz" "$INFORME/initrd" "$ISO"
(cd "$SALIDA" && sha256sum "${ISO##*/}" | tee "${ISO##*/}.sha256")

{
	echo "iso $(stat -c %s "$ISO")"
	echo "squashfs $(xorriso -indev "$ISO" -lsl /LiveOS/squashfs.img 2> /dev/null | awk '{ print $5 }')"
	echo "vmlinuz $(stat -c %s "$INFORME/vmlinuz")"
	echo "initrd $(stat -c %s "$INFORME/initrd")"
	echo "raiz $(du -sb "$M" | cut -f1)"
} > "$INFORME/tamanos.txt"
du -xsm "$M"/usr/lib/firmware/* | sort -rn | sed "s|$M/usr/lib/firmware/||" > "$INFORME/firmware.txt"
rm "$INFORME/vmlinuz" "$INFORME/initrd"
