#!/bin/bash
# Descarga la fuente de Calamares, la verifica contra CALAMARES_SHA512
# (config.env, la suma que Lázaro Linux ya comprobó) y la deja en el
# depósito de fuentes de xbps-src. Si la sha256 de la plantilla no
# coincide, avisa con la suma correcta y la corrige solo en la copia de
# void-packages, para que la compilación siga.
#
# Uso: bash ci/verificar-calamares.sh /ruta/a/void-packages
set -euo pipefail

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../config.env
. "$RAIZ/config.env"
VP=${1:?falta la ruta de void-packages}

v=$CALAMARES_VERSION
archivo=calamares-$v.tar.gz
url=https://codeberg.org/Calamares/calamares/releases/download/v$v/$archivo
destino=$VP/hostdir/sources/pulso-calamares-$v
mkdir -p "$destino"

# Puede haber quedado de otra corrida (ci.yml). codeberg.org a veces acepta
# el pedido y no manda nada: mejor soltarlo pronto y volver a pedir.
if [ ! -e "$destino/$archivo" ]; then
	for intento in $(seq 12); do
		curl -fsSL --speed-limit 1000 --speed-time 20 -o "$destino/$archivo.parte" "$url" && break
		[ "$intento" = 12 ] && { echo "::error::No se pudo bajar $url"; exit 1; }
		sleep 10
	done
	mv "$destino/$archivo.parte" "$destino/$archivo"
fi

sha512=$(sha512sum "$destino/$archivo" | cut -d' ' -f1)
if [ "$sha512" != "$CALAMARES_SHA512" ]; then
	rm "$destino/$archivo"
	echo "::error title=Calamares::La sha512 de $archivo no coincide con config.env ($sha512)"
	exit 1
fi
sha256=$(sha256sum "$destino/$archivo" | cut -d' ' -f1)
echo "Calamares $v: sha512 verificada; sha256 = $sha256"

plantilla=$VP/srcpkgs/pulso-calamares/template
actual=$(sed -n 's/^checksum=//p' "$plantilla")
if [ "$actual" != "$sha256" ]; then
	echo "::warning title=Calamares::La plantilla tiene checksum=$actual; la correcta (verificada por sha512) es $sha256"
	sed -i "s/^checksum=.*/checksum=$sha256/" "$plantilla"
fi

# F0-5: con pybind11, ¿Calamares actualiza el texto de la barra cuando un
# módulo de Python informa avance? (en la rama de GitHub dice "TODO:
# update prettyname"; la plantilla lo corrige en post_patch si hace falta).
echo "::group::Calamares $v, pybind11: Job::emitProgress"
tar -xzOf "$destino/$archivo" "calamares-$v/src/libcalamares/pybind11/PythonJob.cpp" 2>/dev/null \
	| grep -n -A8 '^Job::emitProgress' || echo "(no está src/libcalamares/pybind11/PythonJob.cpp)"
echo "::endgroup::"

# F0-12: qué limita partition.conf en el particionado manual.
echo "::group::Calamares $v, particionado: opciones de partition.conf y lista de sistemas de archivos del manual"
tar -xzOf "$destino/$archivo" "calamares-$v/src/modules/partition/Config.cpp" 2>/dev/null \
	| grep -n -E 'availableFileSystemTypes|allowManualPartitioning|"lvm"|"enable"' || echo "(no está partition/Config.cpp)"
tar -xzOf "$destino/$archivo" "calamares-$v/src/modules/partition/gui/CreatePartitionDialog.cpp" 2>/dev/null \
	| grep -n -B2 -A4 'FileSystemFactory::map()' || echo "(no está CreatePartitionDialog.cpp)"
tar -xzOf "$destino/$archivo" "calamares-$v/src/modules/partition/gui/PartitionPage.cpp" 2>/dev/null \
	| grep -n 'isLVMEnabled' || true
echo "::endgroup::"
