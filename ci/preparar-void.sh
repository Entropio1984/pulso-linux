#!/bin/sh
# Prepara el contenedor de Void de la CI: espejo de config.env, xbps al
# día y los paquetes que se pidan como argumentos. Corre como root dentro
# del contenedor y con sh, porque la imagen puede no traer bash.
#
# Uso: sh ci/preparar-void.sh [paquete ...]
set -eu

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../config.env
. "$RAIZ/config.env"

usar_espejo() {
	mkdir -p /etc/xbps.d
	for f in /usr/share/xbps.d/*-repository-*.conf; do
		[ -e "$f" ] || continue
		sed "s|https://repo-default.voidlinux.org|$VOID_ESPEJO|g" "$f" \
			> "/etc/xbps.d/${f##*/}"
	done
}

usar_espejo
# Primero xbps solo (si hay uno nuevo, el resto lo necesita) y después todo.
xbps-install -Syu xbps || xbps-install -yu xbps
xbps-install -yu
if [ $# -gt 0 ]; then
	xbps-install -y "$@"
fi
# Los paquetes void-repo-* dejan archivos nuevos en /usr/share/xbps.d.
usar_espejo
xbps-install -S
