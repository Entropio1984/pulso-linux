#!/bin/bash
# F1-1: la firma de los paquetes, con las herramientas de verdad (repo/) y
# un servidor que redirige como GitHub.
#
# Usa paquetes chicos hechos acá, sin dependencias, en raíces vacías: así
# no depende de la red ni de lo que se esté compilando. Con los paquetes de
# Pulso y la dirección real corre f1-2-release.sh.
#
# Requiere: sh ci/preparar-void.sh bash python3 openssl
# Uso: bash pruebas/fase1/f1-1-firma.sh
set -uo pipefail

# shellcheck source=../fase0/comun.sh
. "$(cd "$(dirname "$0")" && pwd)/../fase0/comun.sh"
iniciar_prueba f1-1

T=$(mktemp -d)
SERVIDORES=()
trap 'kill "${SERVIDORES[@]}" 2>/dev/null; rm -rf "$T"' EXIT
export XBPS_ARCH=x86_64
FRASE="frase de prueba con espacios"

# --- la clave, con el script que va a usar Julián ----------------------------
printf '%s\n%s\n' "$FRASE" "$FRASE" | sh "$RAIZ/repo/crear-clave.sh" "$T/clave" 2>&1 | tail -n 3
printf '%s\n%s\n' "$FRASE" "$FRASE" | sh "$RAIZ/repo/crear-clave.sh" "$T/otra" >/dev/null 2>&1
export XBPS_PASSPHRASE=$FRASE
P=$T/clave/pulso.pem PUB=$T/clave/pulso.pub.pem
if bash "$RAIZ/repo/firmas.sh" pareja "$P" "$PUB" &&
	! bash "$RAIZ/repo/firmas.sh" pareja "$T/otra/pulso.pem" "$PUB" &&
	! XBPS_PASSPHRASE=mal bash "$RAIZ/repo/firmas.sh" pareja "$P" "$PUB"; then
	pasa "la clave creada es la pareja de su pública; otra clave o una frase mal escrita se rechazan"
else
	falla "la revisión de la pareja de claves no distingue la buena"
fi
if printf '%s\n%s\n' "$FRASE" "$FRASE" | sh "$RAIZ/repo/crear-clave.sh" "$T/clave" >/dev/null 2>&1; then
	falla "crear-clave.sh pisó una clave que ya existía"
else
	pasa "crear-clave.sh no toca una clave que ya existe"
fi

# --- paquetes y repositorio ----------------------------------------------------
# paquete CARPETA NOMBRE VERSIÓN [opción de xbps-create ...]
paquete() {
	local carpeta=$1 nombre=$2 version=$3 d
	shift 3
	d=$(mktemp -d "$T/d.XXXX")
	mkdir -p "$carpeta" "$d/usr/share/$nombre"
	echo "$nombre $version ${CONTENIDO:-}" > "$d/usr/share/$nombre/version"
	(cd "$carpeta" && xbps-create -q -A noarch -n "$nombre-$version" -s "$nombre" "$@" "$d")
}

paquete "$T/nuevos/nonfree" pulso-uno 1_1
paquete "$T/nuevos" pulso-dos 1_1
if sh "$RAIZ/repo/indice.sh" "$P" "$T/nuevos" "$T/repo" && bash "$RAIZ/repo/firmas.sh" carpeta "$T/repo" "$PUB"; then
	pasa "indice.sh junta los paquetes de todas las carpetas, arma el índice y los firma"
else
	falla "indice.sh no armó el repositorio"
fi

python3 "$RAIZ/pruebas/fase1/github_simulado.py" 8790 "$T/repo" &
SERVIDORES+=($!)
python3 "$RAIZ/pruebas/fase1/github_simulado.py" 8791 "$T/repo-otra" &
SERVIDORES+=($!)
sleep 1
URL=http://127.0.0.1:8790/pulso/pulso/releases/download/repo

# raiz NOMBRE [CLAVE_PÚBLICA]: un equipo recién instalado.
raiz() {
	R=$T/r-$1
	mkdir -p "$R/etc/xbps.d" "$R/usr/share/xbps.d" "$R/var/db/xbps/keys"
	echo "repository=${2:-$URL}" > "$R/etc/xbps.d/00-pulso.conf"
	[ -z "${3:-}" ] || python3 "$RAIZ/repo/clave-plist.py" "$3" "$R/var/db/xbps/keys"
}
instalar() { env -u http_proxy -u https_proxy xbps-install -r "$R" -C "$R/etc/xbps.d" -Suy "$@" < /dev/null 2>&1; }
tiene() { [ "$(cat "$R/usr/share/$1/version" 2>/dev/null)" = "$1 $2 " ]; }

raiz con-clave "" "$PUB"
instalar pulso-uno pulso-dos
if tiene pulso-uno 1_1 && tiene pulso-dos 1_1; then
	pasa "con la clave puesta de antemano instala sin preguntar"
else
	falla "con la clave puesta de antemano no instaló"
fi

raiz sin-clave
instalar pulso-uno
if tiene pulso-uno 1_1; then
	falla "sin la clave instaló igual"
else
	pasa "sin la clave, y con la entrada cerrada, se niega"
fi

# La huella y el archivo de clave-plist.py son los que haría xbps.
raiz la-acepta
yes | env -u http_proxy -u https_proxy xbps-install -r "$R" -C "$R/etc/xbps.d" -S >/dev/null 2>&1
if diff -r "$R/var/db/xbps/keys" "$T/r-con-clave/var/db/xbps/keys"; then
	pasa "clave-plist.py escribe el mismo archivo que xbps cuando la persona acepta la clave ($(ls "$R/var/db/xbps/keys"))"
else
	falla "clave-plist.py no escribe lo mismo que xbps"
fi

sh "$RAIZ/repo/indice.sh" "$T/otra/pulso.pem" "$T/nuevos" "$T/repo-otra" > /dev/null
raiz otra-clave http://127.0.0.1:8791/pulso/pulso/releases/download/repo "$PUB"
instalar pulso-uno
if tiene pulso-uno 1_1; then
	falla "aceptó paquetes firmados con otra clave"
else
	pasa "un repositorio firmado con otra clave se rechaza"
fi

# --- un paquete cambiado en el servidor --------------------------------------------
paquete "$T/nuevos2" pulso-uno 2_1
sh "$RAIZ/repo/indice.sh" "$P" "$T/nuevos2" "$T/repo" > /dev/null
cp "$T/repo/pulso-uno-2_1.noarch.xbps" "$T/bueno.xbps"
printf 'x' | dd of="$T/repo/pulso-uno-2_1.noarch.xbps" bs=1 seek=200 conv=notrunc status=none
R=$T/r-con-clave
instalar
if tiene pulso-uno 1_1; then
	pasa "un paquete cambiado en el servidor se rechaza y queda la versión que había"
else
	falla "instaló un paquete cambiado: $(cat "$R/usr/share/pulso-uno/version")"
fi
if bash "$RAIZ/repo/firmas.sh" carpeta "$T/repo" "$PUB"; then
	falla "firmas.sh no vio el paquete cambiado"
else
	pasa "firmas.sh ve el paquete cambiado"
fi
cp "$T/bueno.xbps" "$T/repo/pulso-uno-2_1.noarch.xbps"
instalar
if tiene pulso-uno 2_1; then
	pasa "con el paquete bueno, la actualización sigue sola"
else
	falla "no actualizó con el paquete bueno"
fi

# --- lo que xbps-rindex hace en silencio y no se puede publicar ----------------------
# solo_indice CARPETA: lo que tiene la publicación al empezar, el índice.
solo_indice() { rm -rf "$1"; mkdir -p "$1"; cp "$T/repo/x86_64-repodata" "$1/"; }

solo_indice "$T/pub-repetido"
CONTENIDO=cambiado paquete "$T/repetido" pulso-uno 2_1
if sh "$RAIZ/repo/indice.sh" "$P" "$T/repetido" "$T/pub-repetido"; then
	falla "indice.sh aceptó la misma versión con otro contenido"
else
	pasa "la misma versión con otro contenido se rechaza"
fi

solo_indice "$T/pub-menor"
paquete "$T/menor" pulso-uno 1_9
if sh "$RAIZ/repo/indice.sh" "$P" "$T/menor" "$T/pub-menor"; then
	falla "indice.sh aceptó una versión menor que la publicada"
else
	pasa "una versión menor que la publicada se rechaza"
fi

paquete "$T/libs" pulso-lib 1_1 --shlib-provides "libpulso.so.1"
paquete "$T/libs" pulso-usa 1_1 --shlib-requires "libpulso.so.1"
sh "$RAIZ/repo/indice.sh" "$P" "$T/libs" "$T/repo" > /dev/null
solo_indice "$T/pub-lib"
paquete "$T/libs2" pulso-lib 2_1 --shlib-provides "libpulso.so.2"
if sh "$RAIZ/repo/indice.sh" "$P" "$T/libs2" "$T/pub-lib"; then
	falla "indice.sh dio por buena una biblioteca nueva que deja a otro paquete sin la suya"
else
	pasa "una biblioteca que cambia sin recompilar lo que la usa se rechaza (xbps-rindex la aparta y termina bien)"
fi

paquete "$T/doble/a" pulso-tres 1_1
paquete "$T/doble/b" pulso-tres 1_1
if sh "$RAIZ/repo/indice.sh" "$P" "$T/doble" "$T/pub-doble"; then
	falla "indice.sh aceptó dos veces el mismo paquete"
else
	pasa "el mismo paquete dos veces se rechaza"
fi

# --- la clave de verdad ----------------------------------------------------------
# Con esa revisa las firmas "Publicar paquetes", y los equipos aceptan la que
# trae pulso-base: tienen que ser la misma, y no puede haber otra.
python3 "$RAIZ/repo/clave-plist.py" "$RAIZ/repo/pulso.pub.pem" "$T/clave-real" > "$T/huella"
if diff -r "$T/clave-real" "$RAIZ/srcpkgs/pulso-base/files/claves"; then
	pasa "pulso-base trae la clave pública del repositorio, y ninguna otra (huella y bits: $(cat "$T/huella"))"
else
	falla "la clave de pulso-base no es la de repo/pulso.pub.pem: se rehace con repo/clave-plist.py"
fi

terminar_prueba
