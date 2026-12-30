#!/bin/bash
# Revisa con openssl, sin xbps, que lo que se va a publicar esté firmado
# con la clave de Pulso. Corre fuera del contenedor.
#
# Uso: bash repo/firmas.sh pareja  CLAVE_PRIVADA CLAVE_PUBLICA
#          la privada es la pareja de la pública (frase en XBPS_PASSPHRASE)
#      bash repo/firmas.sh carpeta CARPETA       CLAVE_PUBLICA
#          cada .xbps de la carpeta tiene su firma y es de esa clave
set -euo pipefail

[ $# -eq 3 ] || { sed -n '2,10s/^# \{0,1\}//p' "$0" >&2; exit 2; }
publica=$3
[ -s "$publica" ] || { echo "No está la clave pública: $publica" >&2; exit 1; }

case $1 in
	pareja)
		[ -s "$2" ] || { echo "La clave privada está vacía." >&2; exit 1; }
		de_la_privada=$(openssl pkey -in "$2" -passin env:XBPS_PASSPHRASE -pubout -outform DER 2>/dev/null | sha256sum) || {
			echo "La clave privada no se pudo leer: la frase no es la suya, o no se copió entera." >&2
			exit 1
		}
		if [ "$de_la_privada" != "$(openssl pkey -pubin -in "$publica" -outform DER | sha256sum)" ]; then
			echo "La clave privada no es la pareja de $publica." >&2
			exit 1
		fi
		echo "La clave privada es la pareja de $publica."
		;;
	carpeta)
		estado=0 total=0
		for f in "$2"/*.xbps; do
			[ -e "$f" ] || { echo "No hay paquetes en $2" >&2; exit 1; }
			total=$((total + 1))
			if ! openssl dgst -sha256 -verify "$publica" -signature "$f.sig2" "$f" >/dev/null 2>&1; then
				echo "Firma que falta o no es de esta clave: ${f##*/}" >&2
				estado=1
			fi
		done
		[ "$estado" -eq 0 ] && echo "Firmas correctas: $total"
		exit "$estado"
		;;
	*) echo "No conozco \"$1\"" >&2; exit 2 ;;
esac
