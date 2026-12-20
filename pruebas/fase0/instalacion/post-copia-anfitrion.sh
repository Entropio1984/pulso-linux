#!/bin/sh
# Prototipo de pulso-install --post-copia (fase 0): la parte que corre
# fuera del destino. Pone la red de la live en el destino, corre la parte
# de adentro en el chroot y siempre devuelve /etc/resolv.conf (notas 1.3).
# Lo llama pulsoextras (Calamares); el instalador de texto haría lo mismo.
#
# Uso: post-copia-anfitrion.sh RAIZ IDIOMA TECLADO
# La parte de adentro está en RAIZ/tmp/pulso-prueba/post-copia.sh.
set -eu
AQUI=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=resolv.sh
. "$AQUI/resolv.sh"
# shellcheck source=esquema.sh
. "$AQUI/esquema.sh"

RAIZ=$1
IDIOMA=$2
TECLADO=$3

# El esquema del disco decide si se activa el arranque de prueba de un
# kernel nuevo (notas 2.4); en la fase 0 solo se informa.
e=$(esquema "$RAIZ")
echo "PULSO-DATO esquema del disco: $e"
case $e in no-soportado*) echo "PULSO-DATO aviso: el arranque de prueba de un kernel nuevo queda desactivado ($e)" ;; esac

# Restos de un intento anterior que murió sin devolver resolv.conf.
resolv_devolver "$RAIZ"
resolv_poner "$RAIZ"
trap 'resolv_devolver "$RAIZ"' EXIT
trap 'exit 130' INT TERM HUP

chroot "$RAIZ" /bin/sh /tmp/pulso-prueba/post-copia.sh "$IDIOMA" "$TECLADO"
