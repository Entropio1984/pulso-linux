#!/bin/bash
# Postsetup de void-mklive (-x): recibe la raíz de la live justo antes de
# generar el initramfs y la SquashFS, y guarda en $INFORME lo que la
# fase 0 necesita saber de ella. No cambia nada dentro de la raíz.
set -euo pipefail
ROOTFS=$1
: "${INFORME:?}"

# Base de datos de paquetes (tamaños y dependencias, para medir.py).
cp "$ROOTFS"/var/db/xbps/pkgdb-*.plist "$INFORME/"
xbps-query -r "$ROOTFS" -l > "$INFORME/paquetes.txt"

# Notas de la fase 0, 1.4: si la live trae /boot/grub, el gancho
# 50-grub correría grub-mkconfig dentro del chroot del instalador.
{
	if [ -d "$ROOTFS/boot/grub" ]; then
		echo "SI"
		ls -la "$ROOTFS/boot/grub"
	else
		echo "NO"
	fi
	echo "--- /boot"
	ls -la "$ROOTFS/boot"
	echo "--- /etc/kernel.d"
	find "$ROOTFS/etc/kernel.d" -maxdepth 2 | sed "s|^$ROOTFS||" | sort
} > "$INFORME/boot-grub.txt"

# Notas 1.1: grupos que pedirá users.conf de Calamares.
cp "$ROOTFS/etc/group" "$INFORME/group.txt"
for g in wheel audio video input optical storage scanner lp network bluetooth; do
	if grep -q "^$g:" "$ROOTFS/etc/group"; then echo "$g SI"; else echo "$g NO"; fi
done > "$INFORME/grupos.txt"

# Servicios activados y repositorios que ve la live.
ls -1 "$ROOTFS/etc/runit/runsvdir/default/" > "$INFORME/servicios.txt"
{
	echo "--- /etc/xbps.d"; ls -1 "$ROOTFS/etc/xbps.d" 2>/dev/null || true
	echo "--- /usr/share/xbps.d"; ls -1 "$ROOTFS/usr/share/xbps.d" 2>/dev/null || true
} > "$INFORME/xbps.d.txt"

# F0-15: el initrd de la live. void-mklive lo genera con "dracut -N" (sin
# hostonly) y mete los controladores de red y de video con su firmware.
# Con esta misma raíz se mide cuánto pesaría sin la red (la live no
# arranca por red) y, además, sin nouveau (que trae el firmware GSP de
# NVIDIA). Los initrd se generan en /tmp de la raíz, se miden y se
# borran: la raíz queda como estaba.
kver=$(find "$ROOTFS/usr/lib/modules" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort -V | tail -n 1)
SIN_RED="systemd network network-manager kernel-network-modules qemu-net"
medir_initrd() {
	nombre=$1
	shift
	if chroot "$ROOTFS" dracut -q -N --zstd --add-drivers ahci --force "$@" \
		"/tmp/initrd-$nombre" "$kver" > "$INFORME/dracut-$nombre.log" 2>&1; then
		stat -c %s "$ROOTFS/tmp/initrd-$nombre" > "$INFORME/tamano-initrd-$nombre.txt"
		chroot "$ROOTFS" lsinitrd "/tmp/initrd-$nombre" > "$INFORME/initrd-$nombre-lista.txt" 2>&1 || true
	else
		echo "dracut falló al medir el initrd $nombre (ver dracut-$nombre.log)" >&2
	fi
	rm -f "$ROOTFS/tmp/initrd-$nombre"
}
medir_initrd sin-red --omit "$SIN_RED"
medir_initrd sin-red-ni-nouveau --omit "$SIN_RED" --omit-drivers nouveau
