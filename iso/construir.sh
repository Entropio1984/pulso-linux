#!/bin/bash
# Construye la ISO de prueba de la fase 0 con void-mklive (F0-1, F0-15).
# Corre como root dentro del contenedor de Void (ci/en-void.sh), ya
# preparado con:
#   sh ci/preparar-void.sh bash git kmod xz lzo dosfstools e2fsprogs \
#      squashfs-tools zstd python3 util-linux dracut
#
# Diferencias con la ISO que se publicará:
# - Lleva la consola serie (console=ttyS0) para que la CI pueda entrar a
#   la live en QEMU y revisar qué arrancó.
# - Todavía no lleva paquetes de Pulso (pulso-base, Calamares...): mide
#   el tamaño con sus dependencias y prueba que void-mklive sirve.
set -euo pipefail

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../config.env
. "$RAIZ/config.env"

SALIDA=$RAIZ/salida/iso
export INFORME=$RAIZ/salida/informe-iso
mkdir -p "$SALIDA" "$INFORME"
ISO=$SALIDA/pulso-fase0-x86_64.iso

MK=/tmp/void-mklive
if [ ! -d "$MK" ]; then
	git clone -q https://github.com/void-linux/void-mklive "$MK"
fi
git -C "$MK" checkout -q "$VOID_MKLIVE_REV"
echo "void-mklive en $(git -C "$MK" rev-parse HEAD)" | tee "$INFORME/void-mklive.rev"

mapfile -t PAQUETES < <(sed -e 's/#.*//' "$RAIZ/iso/paquetes-ligera.txt" | tr -s ' \t' '\n' | sed '/^$/d')
echo "${#PAQUETES[@]} paquetes pedidos"

# Lo que se copia sobre la raíz de la live.
INCLUIR=$(mktemp -d)
cp -a "$RAIZ/iso/incluir/." "$INCLUIR/"
# PipeWire con enlaces, como lo hará pulso-base (plan, 2.2): un solo
# arranque de pipewire levanta wireplumber y el servidor de PulseAudio.
mkdir -p "$INCLUIR/etc/xdg/autostart" "$INCLUIR/etc/pipewire/pipewire.conf.d" "$INCLUIR/etc/alsa/conf.d"
ln -sf /usr/share/applications/pipewire.desktop "$INCLUIR/etc/xdg/autostart/"
ln -sf /usr/share/examples/wireplumber/10-wireplumber.conf "$INCLUIR/etc/pipewire/pipewire.conf.d/"
ln -sf /usr/share/examples/pipewire/20-pipewire-pulse.conf "$INCLUIR/etc/pipewire/pipewire.conf.d/"
ln -sf /usr/share/alsa/alsa.conf.d/50-pipewire.conf "$INCLUIR/etc/alsa/conf.d/"
ln -sf /usr/share/alsa/alsa.conf.d/99-pipewire-default.conf "$INCLUIR/etc/alsa/conf.d/"
# Sesión de LightDM con inicio automático (lo configura el dracut de
# void-mklive a partir de este archivo).
mkdir -p "$INCLUIR/etc/lightdm"
echo xfce > "$INCLUIR/etc/lightdm/.session"
# void-mklive copia dueño y permisos: sin esto, /etc de la live queda del
# usuario de la CI y con los permisos de mktemp.
chown -R root:root "$INCLUIR"
find "$INCLUIR" -type d -exec chmod 755 {} +

SERVICIOS="dbus elogind polkitd lightdm NetworkManager chronyd zramen earlyoom socklog-unix nanoklogd"

cd "$MK"
inicio=$(date +%s)
XBPS_INSTALL_CMD="$RAIZ/ci/xbps-install-reintento.sh" ./mklive.sh \
	-a x86_64 \
	-r "$VOID_ESPEJO/current" \
	-k la-latin1 \
	-l es_ES.UTF-8 \
	-s zstd \
	-i zstd \
	-T "Pulso Linux (fase 0)" \
	-C "console=tty0 console=ttyS0,115200" \
	-p "${PAQUETES[*]}" \
	-S "$SERVICIOS" \
	-I "$INCLUIR" \
	-x "$RAIZ/iso/analizar-rootfs.sh" \
	-o "$ISO"
echo "$(( $(date +%s) - inicio ))" > "$INFORME/segundos-mklive.txt"

# Tamaños: la ISO, la SquashFS que lleva y la raíz sin comprimir. La
# SquashFS de void-mklive guarda una imagen ext3 (LiveOS/rootfs.img); se
# monta todo de solo lectura y se recomprime la misma raíz con zstd (lo
# que usa la ISO, nivel 15 por defecto) y con xz, para comparar.
stat -c %s "$ISO" > "$INFORME/tamano-iso.txt"
m_iso=$(mktemp -d); m_sq=$(mktemp -d); m_raiz=$(mktemp -d)
mount -o loop,ro "$ISO" "$m_iso"
mount -o loop,ro "$m_iso/LiveOS/squashfs.img" "$m_sq"
mount -o loop,ro "$m_sq/LiveOS/rootfs.img" "$m_raiz"
stat -c %s "$m_iso/LiveOS/squashfs.img" > "$INFORME/tamano-squashfs.txt"
# El initrd tal como lo hace void-mklive (se compara en medir.py con los
# que midió analizar-rootfs.sh).
stat -c %s "$m_iso/boot/initrd" > "$INFORME/tamano-initrd-iso.txt"
lsinitrd "$m_iso/boot/initrd" > "$INFORME/initrd-iso-lista.txt" 2>&1 || true
ls -la "$m_iso" "$m_iso/boot" "$m_iso/LiveOS" > "$INFORME/iso-contenido.txt" 2>&1 || true
cp "$m_iso/boot/grub/grub_void.cfg" "$INFORME/" 2>/dev/null || true
du -sb "$m_raiz" | cut -f1 > "$INFORME/tamano-rootfs.txt"
du -xsm "$m_raiz"/usr/* "$m_raiz"/var "$m_raiz"/etc "$m_raiz"/boot 2>/dev/null \
	| sort -rn | sed "s|$m_raiz||" > "$INFORME/du-raiz.txt"
du -xsm "$m_raiz"/usr/lib/firmware/* 2>/dev/null \
	| sort -rn | sed "s|$m_raiz||" > "$INFORME/du-firmware.txt"
: > "$INFORME/compresores.txt"
for comp in zstd xz; do
	t0=$(date +%s)
	mksquashfs "$m_raiz" "/tmp/medir-$comp.sqfs" -comp "$comp" -no-progress -quiet >/dev/null
	echo "$comp $(stat -c %s "/tmp/medir-$comp.sqfs") $(( $(date +%s) - t0 ))" >> "$INFORME/compresores.txt"
	rm -f "/tmp/medir-$comp.sqfs"
done
cat "$INFORME/compresores.txt"
umount "$m_raiz" "$m_sq" "$m_iso"
sha256sum "$ISO" | tee "$ISO.sha256"

python3 -I "$RAIZ/iso/medir.py" \
	--informe "$INFORME" \
	--paquetes "$RAIZ/iso/paquetes-ligera.txt" \
	--limite "$LIGERA_LIMITE" \
	> "$INFORME/resumen.md"
cat "$INFORME/resumen.md"

# Los artefactos no siempre se pueden bajar: lo que miran las notas de la
# fase 0 (1.1, 1.4) también va al registro del trabajo.
for f in boot-grub.txt grupos.txt servicios.txt xbps.d.txt du-raiz.txt iso-contenido.txt; do
	echo "::group::$f"
	cat "$INFORME/$f" 2>/dev/null || echo "(no está)"
	echo "::endgroup::"
done
