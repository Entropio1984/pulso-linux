#!/bin/bash
# Pone las capturas de una prueba en el registro del trabajo, en JPEG y
# base64: los artefactos no siempre se pueden bajar.
#
# Uso: ci/capturas.sh PRUEBA [ANCHO]     (salida/pruebas/PRUEBA*/)
for img in salida/pruebas/"$1"*/*.{png,jpg}; do
	[ -f "$img" ] || continue
	echo "=== captura $(basename "$(dirname "$img")")-$(basename "${img%.*}").jpg ==="
	convert "$img" -resize "${2:-960}x>" -quality 75 jpg:- | base64 -w 200
	echo "=== fin de la captura ==="
done
