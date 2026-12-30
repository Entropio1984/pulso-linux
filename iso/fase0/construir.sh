#!/bin/bash
# Construye con void-mklive la ISO de la fase 0. Ya solo la usa la prueba
# de instalación (trabajo "instalacion" de la CI), hasta que el instalador
# de la parte 4 corra desde la ISO Ligera (iso/construir.sh); entonces esta
# carpeta se borra.
#
# Corre como root dentro del contenedor de Void (ci/en-void.sh), ya
# preparado con:
#   sh ci/preparar-void.sh bash git kmod xz lzo dosfstools e2fsprogs \
#      squashfs-tools zstd util-linux dracut
set -euo pipefail

RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=../../config.env
. "$RAIZ/config.env"

SALIDA=$RAIZ/salida/iso
mkdir -p "$SALIDA"
ISO=$SALIDA/pulso-fase0-x86_64.iso

MK=/tmp/void-mklive
if [ ! -d "$MK" ]; then
	git clone -q https://github.com/void-linux/void-mklive "$MK"
fi
git -C "$MK" checkout -q "$VOID_MKLIVE_REV"
echo "void-mklive en $(git -C "$MK" rev-parse HEAD)"

mapfile -t PAQUETES < <(sed -e 's/#.*//' "$RAIZ/iso/fase0/paquetes.txt" | tr -s ' \t' '\n' | sed '/^$/d')
echo "${#PAQUETES[@]} paquetes pedidos"

# Lo que se copia sobre la raíz de la live.
INCLUIR=$(mktemp -d)
cp -a "$RAIZ/iso/fase0/incluir/." "$INCLUIR/"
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
	-o "$ISO"
sha256sum "$ISO" | tee "$ISO.sha256"
