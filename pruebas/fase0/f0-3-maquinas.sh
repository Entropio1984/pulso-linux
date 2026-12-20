#!/bin/bash
# F0-3: dos instalaciones de la misma ISO dan machine-id distintos y
# válidos (notas 1.2). Cada trabajo de instalación de la CI (ext4 y luks)
# sube el suyo; este paso los compara. Que cada uno sea distinto del de
# la imagen de la live y que no cambie al arrancar lo revisan instalar.sh
# y qemu-instalado.py.
#
# Uso: bash pruebas/fase0/f0-3-maquinas.sh salida/maquinas
#      (una carpeta por instalación, cada una con maquina.txt)
set -uo pipefail
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=comun.sh
. "$RAIZ/pruebas/fase0/comun.sh"
iniciar_prueba f0-3
DIR=${1:?falta la carpeta con las instalaciones}

ids=()
for f in "$DIR"/*/maquina.txt; do
	[ -f "$f" ] || continue
	id=$(tr -d ' \n' < "$f")
	n=$(basename "$(dirname "$f")")
	if [[ $id =~ ^[0-9a-f]{32}$ ]]; then
		dato "$n: $id"
		ids+=("$id")
	else
		falla "$n: machine-id inválido: '$id'"
	fi
done
if [ "${#ids[@]}" -lt 2 ]; then
	dudosa "hay ${#ids[@]} machine-id para comparar (hacen falta las dos instalaciones)"
elif [ "$(printf '%s\n' "${ids[@]}" | sort -u | wc -l)" -eq "${#ids[@]}" ]; then
	pasa "las ${#ids[@]} instalaciones de la misma ISO tienen machine-id distintos"
else
	falla "hay instalaciones con el mismo machine-id: ${ids[*]}"
fi
terminar_prueba
