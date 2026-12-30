#!/bin/sh
# xbps-install -S hasta tener el índice que se acaba de publicar: durante
# unos minutos la dirección pública de GitHub puede mostrar el anterior, o
# decir que no hay ninguno (ver repo/publicar.py). Los equipos no esperan
# así: con el índice anterior siguen funcionando.
#
# Corre dentro del contenedor de Void.
# Uso: sh pruebas/fase1/sincronizar.sh ÍNDICE   (el x86_64-repodata esperado)
#   PULSO_PACIENCIA  segundos que espera (900)
set -u

inicio=$(date +%s)
while :; do
	# xbps termina en 0 aunque falte un índice: se mira lo que guardó.
	salida=$(xbps-install -S < /dev/null 2>&1)
	for f in /var/db/xbps/*/x86_64-repodata; do
		if cmp -s "$f" "$1"; then
			echo "El equipo ya tiene el índice nuevo (tardó $(($(date +%s) - inicio)) s)"
			exit 0
		fi
	done
	if [ $(($(date +%s) - inicio)) -gt "${PULSO_PACIENCIA:-900}" ]; then
		echo "$salida" >&2
		echo "La dirección pública no muestra el índice que se publicó" >&2
		exit 1
	fi
	sleep 5
done
