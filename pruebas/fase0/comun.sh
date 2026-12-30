# shellcheck shell=bash
# Funciones comunes de las pruebas de todas las fases (se cargan con ".").
# Cada prueba escribe en salida/pruebas/<id>/: registro.txt (todo lo que
# pasó) y resultado.txt (una línea PASA / NO PASA / NO CONCLUYENTE por
# comprobación). La CI convierte resultado.txt en el resumen del PR.

RAIZ=${RAIZ:-$(cd "$(dirname "$0")/../.." && pwd)}
# shellcheck source=../../config.env
. "$RAIZ/config.env"

iniciar_prueba() {
	PRUEBA=$1
	DIR_PRUEBA=$RAIZ/salida/pruebas/$PRUEBA
	mkdir -p "$DIR_PRUEBA"
	: > "$DIR_PRUEBA/resultado.txt"
	FALLAS=0
	exec > >(tee -a "$DIR_PRUEBA/registro.txt") 2>&1
	echo "== $PRUEBA ($(date -u '+%Y-%m-%d %H:%M UTC'))"
}

pasa() {
	echo "PASA: $*" | tee -a "$DIR_PRUEBA/resultado.txt"
}

falla() {
	echo "NO PASA: $*" | tee -a "$DIR_PRUEBA/resultado.txt"
	echo "::error title=$PRUEBA::$*"
	FALLAS=$((FALLAS + 1))
}

dudosa() {
	echo "NO CONCLUYENTE: $*" | tee -a "$DIR_PRUEBA/resultado.txt"
	echo "::warning title=$PRUEBA::$*"
}

dato() {
	echo "DATO: $*" | tee -a "$DIR_PRUEBA/resultado.txt"
}

terminar_prueba() {
	echo "== $PRUEBA: $FALLAS fallas"
	exit "$FALLAS"
}

# Versión (pkgver) que xbps elegiría para instalar un paquete, según los
# repositorios configurados: primera columna de "xbps-install -n".
version_elegida() {
	xbps-install -n "$@" 2>/dev/null | awk -v p="$1" '
		{ n = $1; sub(/-[^-]+_[0-9]+$/, "", n) }
		n == p { print $1; exit }'
}

# Repositorio del que saldría ese paquete (cuarta columna de "xbps-install -n").
repo_elegido() {
	xbps-install -n "$@" 2>/dev/null | awk -v p="$1" '
		{ n = $1; sub(/-[^-]+_[0-9]+$/, "", n) }
		n == p { print $4; exit }'
}
