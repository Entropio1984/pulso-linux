#!/bin/bash
# F0-8: el repositorio de Pulso (/etc/xbps.d/00-pulso.conf) va primero,
# antes y después de copiar los repositorios de Void a /etc/xbps.d (lo
# que hará pulso-mirrors al cambiar de espejo). Ver docs/notas-fase-0.md,
# 2.2. Corre como root en el contenedor de Void ya preparado.
#
# Se arma un repositorio local con un "nano" falso de versión 0.1, mucho
# menor que el de Void: si xbps lo elige, es por el orden y no por la
# versión.
set -uo pipefail
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=comun.sh
. "$RAIZ/pruebas/fase0/comun.sh"
iniciar_prueba f0-8

# xbps-install -n no muestra nada para un paquete ya instalado.
if xbps-query nano >/dev/null 2>&1; then
	xbps-remove -Ry nano
fi

REPO=/tmp/repo-pulso
CONTENIDO=/tmp/nano-falso
mkdir -p "$REPO" "$CONTENIDO/usr/share/pulso-prueba"
echo "paquete falso de la prueba F0-8" > "$CONTENIDO/usr/share/pulso-prueba/nano"
(cd "$REPO" && xbps-create -A noarch -n nano-0.1_1 -s "nano falso (prueba F0-8)" "$CONTENIDO")
xbps-rindex -a "$REPO"/*.xbps

# Estado de partida: los repositorios de Void solo en /usr/share/xbps.d.
rm -f /etc/xbps.d/*-repository-*.conf /etc/xbps.d/00-pulso.conf
xbps-install -S >/dev/null
de_void=$(version_elegida nano)
dato "versión de nano en Void: ${de_void:-ninguna}"
[ -n "$de_void" ] || falla "no se encontró nano en los repositorios de Void"

mostrar_repos() {
	echo "--- $1"
	ls -1 /etc/xbps.d/ 2>/dev/null | sed 's/^/  \/etc\/xbps.d\//'
	xbps-query -L
}

comprobar() { # $1 descripción, $2 versión esperada
	local elegida repo
	elegida=$(version_elegida nano)
	repo=$(repo_elegido nano)
	if [ "$elegida" = "$2" ]; then
		pasa "$1: xbps elige $elegida (de $repo)"
	else
		falla "$1: xbps elige ${elegida:-nada} (de ${repo:-?}); se esperaba $2"
	fi
}

primer_repo() {
	xbps-query -L | awk 'NR == 1 { print $2 }'
}

# A. Pulso en /etc, Void en /usr/share: gana Pulso aunque su versión sea menor.
echo "repository=$REPO" > /etc/xbps.d/00-pulso.conf
xbps-install -S >/dev/null
mostrar_repos "A: 00-pulso.conf en /etc, Void en /usr/share"
[ "$(primer_repo)" = "$REPO" ] && pasa "A: xbps-query -L lista primero el repositorio de Pulso" \
	|| falla "A: el primer repositorio es $(primer_repo), no el de Pulso"
comprobar "A: Pulso primero, Void en /usr/share" nano-0.1_1

# B. pulso-mirrors copia los de Void a /etc/xbps.d (00-repository-main.conf).
for f in /usr/share/xbps.d/*-repository-*.conf; do
	sed "s|https://repo-default.voidlinux.org|$VOID_ESPEJO|g" "$f" > "/etc/xbps.d/${f##*/}"
done
xbps-install -S >/dev/null
mostrar_repos "B: Void copiado a /etc/xbps.d"
[ "$(primer_repo)" = "$REPO" ] && pasa "B: con Void en /etc/xbps.d, Pulso sigue primero" \
	|| falla "B: el primer repositorio es $(primer_repo), no el de Pulso"
comprobar "B: 00-pulso.conf antes de 00-repository-main.conf" nano-0.1_1

# C. Control: con el nombre 00-repository-pulso.conf ("p" > "m") Pulso queda
#    después de Void y pierde. Confirma que el nombre importa.
mv /etc/xbps.d/00-pulso.conf /etc/xbps.d/00-repository-pulso.conf
xbps-install -S >/dev/null
mostrar_repos "C: nombre 00-repository-pulso.conf"
comprobar "C (control): con 00-repository-pulso.conf gana Void" "$de_void"
mv /etc/xbps.d/00-repository-pulso.conf /etc/xbps.d/00-pulso.conf

# D. bestmatching=true: gana la versión más alta, de cualquier repositorio.
#    Por eso nvidia470 de Pulso lleva revision=100.
echo "bestmatching=true" > /etc/xbps.d/99-prueba-bestmatching.conf
xbps-install -S >/dev/null
comprobar "D: con bestmatching=true gana la versión más alta" "$de_void"
rm -f /etc/xbps.d/99-prueba-bestmatching.conf

# Limpieza: el contenedor queda como estaba.
rm -f /etc/xbps.d/00-pulso.conf
xbps-install -S >/dev/null
terminar_prueba
