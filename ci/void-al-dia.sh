#!/bin/bash
# Pone void-packages al día con lo que Void publica hoy. xbps-src se guía
# por dos cosas que envejecen con la revisión fijada (config.env):
#
# - La versión de cada plantilla. Usa el paquete compilado de Void solo si
#   es exactamente la misma; si no, compila la dependencia desde la fuente,
#   y lo de Pulso sale enlazado con algo que nadie más tiene.
# - common/shlibs, que dice de qué paquete es cada biblioteca. Si una
#   cambió de soname, no la conoce y corta con "UNKNOWN PKG".
#
# Las dos pasaron con kpmcore el 30-12-2026. Manda lo publicado, que es lo
# que tienen los equipos, sea más nuevo o más viejo que la revisión fijada.
#
# Uso: bash ci/void-al-dia.sh VOID_PACKAGES REPOSITORIO...
# (los repositorios que usa xbps-src y no están en /etc/xbps.d)
set -euo pipefail

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
VP=$1
shift
REPOS=()
for r in "$@"; do REPOS+=(-R "$r"); done

xbps-install -S "${REPOS[@]}"

echo "::group::Plantillas puestas en la versión que Void publica hoy"
n=0
while read -r paquete publicada plantilla; do
	if [ "$publicada" = "?" ] || [ "$publicada" = "$plantilla" ] || [ -d "$RAIZ/srcpkgs/$paquete" ]; then
		continue
	fi
	sed -i -e "0,/^version=/s|^version=.*|version=${publicada%_*}|" \
		-e "0,/^revision=/s|^revision=.*|revision=${publicada##*_}|" "$VP/srcpkgs/$paquete/template"
	echo "$paquete: $plantilla -> $publicada"
	n=$((n + 1))
done < <(xbps-checkvers "${REPOS[@]}" -D "$VP" -s -f '%t %r %s')
echo "::endgroup::"
echo "$n plantillas cambiadas"

# Solo bibliotecas que common/shlibs ya conoce con otro número: las demás
# son internas de algún programa.
echo "::group::Bibliotecas con otro soname"
xbps-query -R "${REPOS[@]/#-R/--repository}" -p shlib-provides -s '' |
	sed -n 's/^\([^ ]*\): \([^ ]*\) (.*)$/\2 \1/p' |
	awk '{ nombre = $1; sub(/\.so.*/, ".so", nombre) }
		NR == FNR { if (!/^#/) { hay[$1]; conocido[nombre] }; next }
		nombre in conocido && !($1 in hay) { print; hay[$1] }' "$VP/common/shlibs" - |
	tee -a "$VP/common/shlibs"
echo "::endgroup::"
