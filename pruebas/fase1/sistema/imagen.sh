#!/bin/bash
# Arma el disco de F1-4 y F1-5: un Void con los paquetes de Pulso y lo que
# después hará el instalador (parte 4): una cuenta, los servicios de la
# lista, el idioma y la hora. No lleva GRUB, porque QEMU arranca el kernel
# directo. El instalador y el menú se prueban en las partes 3 y 4.
#
# Corre como root en el contenedor de Void, preparado con
#   sh ci/preparar-void.sh bash e2fsprogs util-linux
# Uso: bash pruebas/fase1/sistema/imagen.sh CARPETA
#      (con los .xbps que compiló la CI, en cualquier subcarpeta)
# Deja en salida/sistema: disco.img, vmlinuz e initramfs.img, y cifrado.img,
# un segundo disco con la clave "otra"
set -euo pipefail

RAIZ=$(cd "$(dirname "$0")/../../.." && pwd)
AQUI=$RAIZ/pruebas/fase1/sistema
S=$RAIZ/salida/sistema
mkdir -p "$S"

REPO=$(mktemp -d)
find "$1" -name 'pulso-*.xbps' -exec cp -n {} "$REPO/" \;
xbps-rindex -a "$REPO"/*.xbps > /dev/null

M=$(mktemp -d)
truncate -s 10G "$S/disco.img"
mkfs.ext4 -q -F -L pulso-raiz "$S/disco.img"
mount -o loop "$S/disco.img" "$M"
trap 'umount -R "$M" 2>/dev/null || umount -Rl "$M"' EXIT

mkdir -p "$M"/{dev,proc,sys,run} "$M/var/db/xbps/keys"
mount --rbind --make-rslave /dev "$M/dev"
mount -t proc proc "$M/proc"
mount --rbind --make-rslave /sys "$M/sys"
cp /var/db/xbps/keys/* "$M/var/db/xbps/keys/"

# Los repositorios del contenedor más el de esta corrida. El recorte de
# Pulso va desde el primer paquete, como en la ISO.
CONF=$(mktemp -d)
cp /etc/xbps.d/*.conf "$RAIZ/srcpkgs/pulso-base/files/xbps.d/10-pulso-trim.conf" "$CONF/"
echo "repository=$REPO" > "$CONF/0-prueba.conf"

echo "::group::Instalar el sistema"
inicio=$(date +%s)
# mousepad está entre los favoritos del menú y viene suelto en la lista de
# la ISO: si falta, Whisker lo borra de los ajustes de la cuenta.
sh "$RAIZ/ci/xbps-install-reintento.sh" -Sy -r "$M" -C "$CONF" -c /var/cache/xbps \
	base-system pulso-desktop-xfce mousepad python3 xdotool </dev/null
echo "::endgroup::"
echo "$(xbps-query -r "$M" -l | wc -l) paquetes en $(($(date +%s) - inicio)) s"
if xbps-query -r "$M" -l | grep -v '^ii'; then
	echo "Hay paquetes sin configurar" >&2
	exit 1
fi

echo "::group::Lo de Void con lo que se cruza Pulso, por si cambia"
for f in "$M"/etc/sv/{lightdm,NetworkManager}/run "$M"/etc/{lightdm/Xsession,profile,profile.d/*.sh,runit/2}; do
	echo "--- ${f#"$M"}"
	cat "$f" || true
done
ls -d "$M"/usr/local/share/*
echo "::endgroup::"

# Lo que hará el instalador.
echo pulso-prueba > "$M/etc/hostname"
echo "LANG=es_ES.UTF-8" > "$M/etc/locale.conf"
sed -i 's/^#\(es_ES.UTF-8\)/\1/' "$M/etc/default/libc-locales"
chroot "$M" xbps-reconfigure -f glibc-locales > /dev/null
ln -sf /usr/share/zoneinfo/America/Bogota "$M/etc/localtime"
echo "LABEL=pulso-raiz / ext4 defaults 0 1" > "$M/etc/fstab"
chroot "$M" useradd -m -c Julia -G wheel,audio,video -s /bin/bash julia
printf 'julia:clave\nroot:clave\n' | chroot "$M" chpasswd -c SHA512
cat "$M"/usr/share/pulso/servicios/* | while read -r s; do
	ln -s "/etc/sv/$s" "$M/etc/runit/runsvdir/default/"
done

# El initramfs se vuelve a hacer con el idioma ya elegido, como lo hará el
# instalador al final. dracut mira este equipo, y el disco arranca en QEMU:
# el controlador de su gráfica se agrega a mano.
echo 'add_drivers+=" bochs "' > "$M/etc/dracut.conf.d/90-prueba-qemu.conf"
K=$(ls "$M/usr/lib/modules")
inicio=$(date +%s)
chroot "$M" dracut --quiet --force "/boot/initramfs-$K.img" "$K"
echo "initramfs hecho en $(($(date +%s) - inicio)) s"

# Lo de la prueba: el agente, algo viejo en /tmp y una tarea atrasada, con
# una espera corta en lugar de los 10 minutos.
install -Dm755 -t "$M/usr/libexec/pulso-prueba" "$AQUI/agente.sh" "$AQUI/en-sesion.py" "$AQUI/ajustes.py"
install -m644 "$AQUI/etapa1.sh" "$M/etc/runit/core-services/00-prueba.sh"
mkdir -p "$M/etc/sv/pulso-prueba" "$M/tmp/de-antes" "$M/var/lib/pulso/tareas"
printf '#!/bin/sh\nexec /usr/libexec/pulso-prueba/agente.sh\n' > "$M/etc/sv/pulso-prueba/run"
chmod 755 "$M/etc/sv/pulso-prueba/run"
ln -s /etc/sv/pulso-prueba "$M/etc/runit/runsvdir/default/"
touch "$M/tmp/de-antes/archivo" "$M/var/lib/pulso/tareas/limpieza"
touch -d '8 days ago' "$M/var/lib/pulso/tareas/trim"
sed -i '2i export PULSO_ESPERA=20' "$M/etc/sv/pulso-trim/run"

# Con pocas vueltas, para que abra enseguida.
truncate -s 32M "$M/cifrado.img"
printf otra | chroot "$M" cryptsetup luksFormat -q --type luks2 --label pulso-datos \
	--pbkdf pbkdf2 --pbkdf-force-iterations 1000 --key-file - /cifrado.img
mv "$M/cifrado.img" "$S/"

# El kernel y el initramfs que hizo dracut con los ajustes de pulso-base.
cp "$M"/boot/vmlinuz-* "$S/vmlinuz"
cp "$M"/boot/initramfs-*.img "$S/initramfs.img"
chmod 644 "$S/vmlinuz" "$S/initramfs.img"
chroot "$M" sh -c 'lsinitrd /boot/initramfs-*.img' > "$S/initramfs.txt"
echo "initramfs: $(($(stat -c %s "$S/initramfs.img") / 1048576)) MiB"
if grep -E 'gpu/drm/nouveau|firmware/nvidia/' "$S/initramfs.txt" | head -n 3 | grep .; then
	echo "El initramfs no tendría que llevar nouveau" >&2
	exit 1
fi
for modulo in ahci nvme usb-storage xhci-pci ext4; do
	grep -q "/$modulo.ko" "$S/initramfs.txt" || grep -q "/$modulo.ko" "$M"/usr/lib/modules/*/modules.builtin ||
		{ echo "Al initramfs le falta $modulo" >&2; exit 1; }
done
for archivo in usr/share/plymouth/themes/pulso/pulso.plymouth usr/share/pulso/emergencia/falta.es \
	hooks/pre-trigger/11-prioridad.sh hooks/emergency/99-emergencia.sh; do
	grep -q "$archivo" "$S/initramfs.txt" || { echo "Al initramfs le falta $archivo" >&2; exit 1; }
done
du -xsm "$M" | cut -f1 | sed 's/$/ MiB instalados/'
