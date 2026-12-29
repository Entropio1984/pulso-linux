#!/bin/bash
# Construye la ISO de prueba de la GT 740 (F0-14): linux-lts con el
# nvidia470 de Pulso ya compilado. Corre como root dentro del contenedor
# de Void (ci/en-void.sh), con los paquetes de nvidia470 ya compilados en
# salida/void-packages/hostdir (ci/xbps-src.sh nvidia470 o el artefacto
# paquetes-nvidia470).
#
# No es la ISO de Pulso: no instala nada. Ver iso/gt740/LEEME.md.
set -euo pipefail

RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=../../config.env
. "$RAIZ/config.env"
AQUI=$RAIZ/iso/gt740
NONFREE=$RAIZ/salida/void-packages/hostdir/binpkgs/nonfree
[ -e "$NONFREE/x86_64-repodata" ] || { echo "falta el nvidia470 compilado en $NONFREE" >&2; exit 1; }

SALIDA=$RAIZ/salida/iso-gt740
mkdir -p "$SALIDA"
ISO=$SALIDA/pulso-prueba-gt740-x86_64.iso

MK=/tmp/void-mklive
[ -d "$MK" ] || git clone -q https://github.com/void-linux/void-mklive "$MK"
git -C "$MK" checkout -q -f "$VOID_MKLIVE_REV"

MAPA=la-latin1
IDIOMA=es_ES.UTF-8
# console=tty0 al final: /dev/console es la pantalla (en el equipo real no
#     hay consola serie). La CI entra por ttyS0.
# ibt=off: el módulo cerrado no cumple IBT (F0-9).
EXTRA="console=ttyS0,115200 console=tty0 ibt=off rd.driver.blacklist=nouveau"

# El menú es propio y el mismo en isolinux (BIOS) y en GRUB (UEFI, y el
# "modo grub2" de Ventoy en BIOS). Las entradas de void-mklive quedan en
# un submenú.
cp "$AQUI/isolinux.cfg.in" "$MK/isolinux/isolinux.cfg.in"
G=$MK/grub/grub_void.cfg
sed -i 's/^default=linux$/default=nvidia/; s/^timeout=15$/timeout=30/' "$G.pre"
if [ "$(grep -cE '^(default=nvidia|timeout=30)$' "$G.pre")" -ne 2 ]; then
	echo "el menú de GRUB de void-mklive cambió: revisar $G.pre" >&2
	exit 1
fi
{
	awk -v mapa="$MAPA" -v idioma="$IDIOMA" -v extra="$EXTRA" -f "$AQUI/menu-grub.awk" "$AQUI/isolinux.cfg.in"
	echo 'submenu "Otras entradas (void-mklive)" --id mklive {'
} >> "$G.pre"
sed -i '1i }' "$G.post"

mapfile -t PAQUETES < <(sed -e 's/#.*//' "$AQUI/paquetes.txt" | tr -s ' \t' '\n' | sed '/^$/d')

# Los archivos del repositorio son del usuario de la CI; en la live
# tienen que ser de root (void-mklive copia dueño y permisos).
INCLUIR=$(mktemp -d)
cp -a "$AQUI/incluir/." "$INCLUIR/"
mkdir -p "$INCLUIR/etc/lightdm"
echo xfce > "$INCLUIR/etc/lightdm/.session"
chown -R root:root "$INCLUIR"
find "$INCLUIR" -type d -exec chmod 755 {} +

cd "$MK"
# -r: el último va primero en la lista de xbps, así que nvidia470 sale del
#     repositorio de Pulso.
# -g linux-headers: dkms pide los encabezados del kernel principal, que
#     esta ISO no lleva; sin esto compilaría el módulo dos veces.
XBPS_INSTALL_CMD="$RAIZ/ci/xbps-install-reintento.sh" ./mklive.sh \
	-a x86_64 \
	-v linux-lts \
	-r "$VOID_ESPEJO/current" \
	-r "$NONFREE" \
	-g linux-headers \
	-k "$MAPA" \
	-l "$IDIOMA" \
	-s zstd \
	-i zstd \
	-T "Pulso Linux (prueba GT 740)" \
	-C "$EXTRA" \
	-p "${PAQUETES[*]}" \
	-S "dbus lightdm NetworkManager chronyd socklog-unix nanoklogd" \
	-I "$INCLUIR" \
	-x "$AQUI/revisar-rootfs.sh" \
	-o "$ISO"
cd "$SALIDA"
sha256sum "${ISO##*/}" | tee "${ISO##*/}.sha256"
ls -l "$ISO"
