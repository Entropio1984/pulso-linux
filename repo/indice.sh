#!/bin/sh
# Agrega paquetes recién compilados al índice de un repositorio de xbps y
# los firma. Corre dentro de Void (ahí está xbps-rindex) y sin red: la
# publicación le da la clave privada y un contenedor con "--network none".
# En sh y no en bash, porque la imagen de Void puede no traerlo.
#
# Uso: sh repo/indice.sh CLAVE_PRIVADA NUEVOS CARPETA
#   NUEVOS   de dónde salen los .xbps nuevos (también en subcarpetas:
#            xbps-src los reparte en nonfree/ y multilib/nonfree/)
#   CARPETA  la que se publica. Si ya tiene el índice publicado
#            (x86_64-repodata), se le agregan los nuevos; los paquetes
#            viejos no hacen falta.
# La frase de la clave va en XBPS_PASSPHRASE.
set -eu

[ $# -eq 3 ] || { echo "uso: $0 CLAVE_PRIVADA NUEVOS CARPETA" >&2; exit 2; }
clave=$1 nuevos=$2 carpeta=$3
export XBPS_ARCH=x86_64
unset XBPS_TARGET_ARCH

mkdir -p "$carpeta"
lista=$(find "$nuevos" -name '*.xbps' | sort)
[ -n "$lista" ] || { echo "No hay paquetes en $nuevos" >&2; exit 1; }

# Todos a la misma carpeta: una Release de GitHub no tiene subcarpetas.
para_indice=
for f in $lista; do
	n=${f##*/}
	[ ! -e "$carpeta/$n" ] || { echo "$n está dos veces en $nuevos" >&2; exit 1; }
	cp "$f" "$carpeta/$n"
	para_indice="$para_indice $carpeta/$n"
done

# shellcheck disable=SC2086
xbps-rindex -a $para_indice

# "xbps-rindex -a" termina en 0 aunque el paquete no llegue a nadie. Dos
# casos: aparta los nuevos ("Staged") si otro paquete del índice todavía usa
# una biblioteca que cambió, y salta el que tiene una versión igual o menor
# que la publicada (con otro contenido, el índice quedaría con la suma del
# viejo).
if xbps-query -i --repository="$carpeta" -L | grep -q '(Staged)'; then
	echo "Falta recompilar lo que usa la biblioteca que cambió (arriba)." >&2
	exit 1
fi
estado=0
for f in $para_indice; do
	pkgver=${f##*/}
	pkgver=${pkgver%.xbps}
	pkgver=${pkgver%.*}
	nombre=$(xbps-uhelper getpkgname "$pkgver")
	quedo=$(xbps-query -i --repository="$carpeta" -p pkgver "$nombre" 2>/dev/null || true)
	if [ "$quedo" != "$pkgver" ]; then
		echo "$pkgver no entró en el índice (quedó: ${quedo:-ninguno})" >&2
		estado=1
	elif [ "$(xbps-query -i --repository="$carpeta" -p filename-sha256 "$nombre")" != "$(xbps-digest "$f")" ]; then
		echo "$pkgver ya está publicado con otro contenido: falta subir su revisión" >&2
		estado=1
	fi
done
[ "$estado" -eq 0 ] || exit 1

# El índice solo lleva la clave pública y quién firma; lo firmado es cada
# paquete (.sig2).
xbps-rindex --privkey "$clave" --signedby "Pulso Linux" --sign "$carpeta"
# shellcheck disable=SC2086
xbps-rindex --privkey "$clave" --sign-pkg $para_indice
for f in $para_indice; do
	[ -s "$f.sig2" ] || { echo "Falta la firma de ${f##*/}" >&2; exit 1; }
done
echo "Paquetes nuevos en el índice y firmados: $(echo "$lista" | wc -l)"
