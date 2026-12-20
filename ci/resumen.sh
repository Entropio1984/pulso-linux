#!/bin/bash
# Convierte los resultado.txt de las pruebas de la fase 0 en tablas
# Markdown para el resumen del trabajo en GitHub Actions.
#
# Uso: bash ci/resumen.sh [salida/pruebas] >> "$GITHUB_STEP_SUMMARY"
dir=${1:-salida/pruebas}
for f in "$dir"/*/resultado.txt; do
	[ -s "$f" ] || continue
	id=$(basename "$(dirname "$f")")
	echo "### ${id^^}"
	echo
	echo "| Resultado | Detalle |"
	echo "|---|---|"
	while IFS= read -r linea; do
		estado=${linea%%: *}
		texto=${linea#*: }
		case $estado in
			PASA) e="✅ pasa" ;;
			"NO PASA") e="❌ no pasa" ;;
			"NO CONCLUYENTE") e="⚠️ no concluyente" ;;
			AVISO) e="⚠️ aviso" ;;
			DATO) e="ℹ️ dato" ;;
			*) e=$estado ;;
		esac
		echo "| $e | ${texto//|/\\|} |"
	done < "$f"
	echo
done
