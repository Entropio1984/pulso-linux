#!/bin/bash
# F0-4: /etc/resolv.conf del destino queda igual que antes de instalar,
# termine como termine la --post-copia (notas 1.3, #66 del plan).
#
# Prueba resolv.sh, el prototipo para cuando la instalación baje paquetes
# (los controladores de NVIDIA, fase 2), con las tres formas en que puede
# venir resolv.conf en el destino (enlace, archivo o ausente) y cuatro
# finales: éxito, error, cancelación (TERM) y SIGKILL, que no corre el
# trap; ahí lo arregla el intento siguiente, que empieza devolviendo lo
# que haya quedado.
#
# Corre como root en un contenedor de Void preparado con
#   sh ci/preparar-void.sh bash
set -uo pipefail
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=comun.sh
. "$RAIZ/pruebas/fase0/comun.sh"
iniciar_prueba f0-4
LIB=$RAIZ/pruebas/fase0/resolv.sh

ORIGEN=$(mktemp)
echo "nameserver 192.0.2.53 # el de la live" > "$ORIGEN"

firma() { # cómo está resolv.conf en una raíz
	f=$1/etc/resolv.conf
	if [ -L "$f" ]; then
		echo "enlace:$(readlink "$f")"
	elif [ -f "$f" ]; then
		echo "archivo:$(sha256sum < "$f" | cut -c1-16)"
	elif [ -e "$f" ]; then
		echo "otra-cosa"
	else
		echo "ausente"
	fi
}

for tipo in enlace archivo ausente; do
	for final in exito error cancelar sigkill; do
		R=$(mktemp -d)
		mkdir -p "$R/etc"
		case $tipo in
		enlace) ln -s /run/NetworkManager/resolv.conf "$R/etc/resolv.conf" ;;
		archivo) echo "nameserver 198.51.100.1 # el del destino" > "$R/etc/resolv.conf" ;;
		esac
		antes=$(firma "$R")
		# Lo mismo que una --post-copia con red, con el chroot reemplazado
		# por lo que pasa al final. (El paréntesis de afuera es para que
		# bash no anuncie "Killed".)
		(sh -c '
			. "$1"
			R=$2
			resolv_devolver "$R"
			resolv_poner "$R" "$3"
			trap "resolv_devolver \"\$R\"" EXIT
			trap "exit 130" INT TERM HUP
			cmp -s "$R/etc/resolv.conf" "$3" && touch "$R/durante-ok"
			case $4 in
			exito) exit 0 ;;
			error) exit 3 ;;
			cancelar) kill -TERM $$; sleep 5 ;;
			sigkill) kill -KILL $$ ;;
			esac
		' sh "$LIB" "$R" "$ORIGEN" "$final" > /dev/null 2>&1; exit $?) 2> /dev/null
		codigo=$?
		nota=
		if [ "$final" = sigkill ]; then
			nota=" (quedó $(firma "$R"); lo devolvió el intento siguiente)"
			sh -c '. "$1"; resolv_devolver "$2"' sh "$LIB" "$R"
		fi
		despues=$(firma "$R")
		restos=
		for x in "$R"/etc/* "$R"/etc/.[!.]*; do
			[ -e "$x" ] || [ -L "$x" ] || continue
			[ "${x##*/}" = resolv.conf ] || restos="$restos ${x##*/}"
		done
		caso="$tipo + $final (código $codigo)"
		if [ ! -e "$R/durante-ok" ]; then
			falla "$caso: durante la instalación resolv.conf no tenía el contenido de la live"
		elif [ "$antes" != "$despues" ]; then
			falla "$caso: antes $antes, después $despues$nota"
		elif [ -n "$restos" ]; then
			falla "$caso: quedaron restos: $restos"
		else
			pasa "$caso: resolv.conf quedó igual ($despues)$nota"
		fi
		rm -rf "$R"
	done
done
rm -f "$ORIGEN"
terminar_prueba
