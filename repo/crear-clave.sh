#!/bin/sh
# Crea la clave que firma los paquetes de Pulso Linux. Se corre UNA vez, en
# un equipo de confianza, y nunca en GitHub ni en un servidor. Los pasos
# completos están en repo/LEEME.md.
#
# Uso: sh repo/crear-clave.sh [CARPETA]     (por defecto ~/clave-pulso)
#
# Deja en la carpeta:
#   pulso.pem      la clave privada, cifrada con la frase que se escribe acá
#   pulso.pub.pem  la clave pública: esta sí se comparte
set -eu
umask 077

carpeta=${1:-$HOME/clave-pulso}
command -v openssl >/dev/null || { echo "Falta openssl. Instálalo y vuelve a empezar." >&2; exit 1; }
if [ -e "$carpeta/pulso.pem" ]; then
	echo "Ya hay una clave en $carpeta y no se toca." >&2
	echo "Con otra clave, los equipos instalados dejarían de aceptar paquetes nuevos." >&2
	exit 1
fi

pedir() {
	printf '%s' "$1" >&2
	if [ -t 0 ]; then
		trap 'stty echo' EXIT INT TERM
		stty -echo
		IFS= read -r respuesta
		stty echo
		trap - EXIT INT TERM
		echo >&2
	else
		IFS= read -r respuesta
	fi
}

echo "Escribe una frase larga para proteger la clave (no se ve mientras escribes)." >&2
echo "Guárdala aparte: sin la frase, la clave no sirve y no hay forma de recuperarla." >&2
pedir "Frase: "
XBPS_PASSPHRASE=$respuesta
pedir "La misma frase otra vez: "
if [ "$XBPS_PASSPHRASE" != "$respuesta" ]; then
	echo "Las dos frases no son iguales. No se creó nada." >&2
	exit 1
fi
if [ "${#XBPS_PASSPHRASE}" -lt 12 ]; then
	echo "Muy corta: usa al menos 12 caracteres. No se creó nada." >&2
	exit 1
fi
export XBPS_PASSPHRASE

mkdir -p "$carpeta"
echo "Creando la clave (unos segundos)..." >&2
# 4096 bits, como la de Void.
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:4096 -aes-256-cbc \
	-pass env:XBPS_PASSPHRASE -out "$carpeta/pulso.pem.nueva" 2>/dev/null
openssl pkey -in "$carpeta/pulso.pem.nueva" -passin env:XBPS_PASSPHRASE \
	-pubout -out "$carpeta/pulso.pub.pem"
mv "$carpeta/pulso.pem.nueva" "$carpeta/pulso.pem"
chmod 644 "$carpeta/pulso.pub.pem"
unset XBPS_PASSPHRASE

cat <<FIN

Listo. En $carpeta quedaron:
  pulso.pem       PRIVADA. No la mandes por ningún chat ni la subas al repositorio.
  pulso.pub.pem   pública. Esta es la que va en el repositorio.

Sigue con los pasos de repo/LEEME.md, "Crear la clave".
FIN
