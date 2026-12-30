#!/bin/bash
# Corre los casos de una prueba con QEMU, varios a la vez, y deja en el
# registro del trabajo lo que dijo cada uno y, al final, los resultados
# juntos.
#
# Uso: ci/casos.sh PRUEBA CUANTOS "CASO ..." ORDEN [ARGUMENTO ...]
#      CUANTOS: a la vez. A ORDEN se le agrega: --caso CASO --salida
#      salida/pruebas/PRUEBA-CASO
set -uo pipefail
PRUEBA=$1 estado=0
export PRUEBA
# shellcheck disable=SC2016,SC2086 # los resuelve el sh de cada caso; una palabra por caso
printf '%s\n' $3 | xargs -P "$2" -I CASO sh -c '
	d=salida/pruebas/$PRUEBA-CASO
	mkdir -p "$d"
	"$@" --caso CASO --salida "$d" > "$d/registro.txt" 2>&1' _ "${@:4}" || estado=1
for r in salida/pruebas/"$PRUEBA"-*/registro.txt; do
	echo "::group::$(basename "$(dirname "$r")")"
	cat "$r"
	echo "::endgroup::"
done
grep -h -E '^((NO )?PASA|DATO):' salida/pruebas/"$PRUEBA"-*/registro.txt
exit "$estado"
