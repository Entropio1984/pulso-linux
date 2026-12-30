#!/bin/bash
# Firma lo que preparó "plan.py juntar" y deja lista la carpeta que sube
# publicar.py. Corre en el anfitrión de GitHub Actions; xbps-rindex sale de
# la imagen de Void, que se usa sin red y solo ve estas carpetas.
#
# Lo corren el flujo "Publicar paquetes", con la clave de Pulso, y la
# prueba F1-2 de la CI, con una de un solo uso.
#
# Uso: bash repo/firmar.sh CARPETA SALIDA CLAVE_PUBLICA
#   PULSO_CLAVE      el contenido de la clave privada (pulso.pem)
#   XBPS_PASSPHRASE  su frase
set -euo pipefail

[ $# -eq 3 ] || { echo "uso: $0 CARPETA SALIDA CLAVE_PUBLICA" >&2; exit 2; }
[ -n "${PULSO_CLAVE:-}" ] || { echo "Falta la clave: el secreto PULSO_CLAVE del entorno \"publicar\" (repo/LEEME.md)" >&2; exit 1; }
RAIZ=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../config.env
. "$RAIZ/config.env"
mkdir -p "$2"
carpeta=$(realpath "$1") salida=$(realpath "$2") publica=$3

# La clave queda en memoria, nunca en el disco. Al pegarla en GitHub se le
# pueden colar retornos de carro.
T=$(mktemp -d /dev/shm/firmar.XXXXXX)
trap 'rm -rf "$T"' EXIT
printf '%s\n' "$PULSO_CLAVE" | tr -d '\r' > "$T/clave"
unset PULSO_CLAVE
bash "$RAIZ/repo/firmas.sh" pareja "$T/clave" "$publica"

for f in x86_64-repodata publicado.json desde.txt; do
	[ ! -e "$carpeta/$f" ] || cp "$carpeta/$f" "$salida/"
done

for intento in 1 2 3 4; do
	docker image inspect "$VOID_IMAGEN" >/dev/null 2>&1 || docker pull -q "$VOID_IMAGEN" && break
	[ "$intento" -lt 4 ] || exit 1
	sleep $((intento * 10))
done
docker run --rm --network none -e XBPS_PASSPHRASE \
	-v "$T/clave:/clave:ro" -v "$RAIZ/repo:/repo:ro" \
	-v "$carpeta/nuevos:/nuevos:ro" -v "$salida:/salida" \
	"$VOID_IMAGEN" sh /repo/indice.sh /clave /nuevos /salida
sudo chown -R "$(id -u):$(id -g)" "$salida"
bash "$RAIZ/repo/firmas.sh" carpeta "$salida" "$publica"
