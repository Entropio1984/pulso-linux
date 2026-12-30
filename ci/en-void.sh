#!/bin/bash
# Corre un comando dentro del contenedor de Void de config.env, con el
# repositorio montado en /w. Se usa desde los pasos de GitHub Actions
# (en el anfitrión) para poder liberar disco antes y subir artefactos
# después sin depender de Node dentro del contenedor.
#
# Uso: ci/en-void.sh comando [argumento ...]
# VOID_DOCKER_EXTRA (opcional): más opciones para docker run, separadas
# por espacios (la prueba de instalación monta /run/udev del anfitrión).
# PULSO_VOID_PACKAGES_REV (opcional): otra revisión de void-packages, para
# la prueba semanal (ci/xbps-src.sh).
set -euo pipefail

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../config.env
. "$RAIZ/config.env"

if ! docker image inspect "$VOID_IMAGEN" >/dev/null 2>&1; then
	for intento in 1 2 3 4; do
		docker pull -q "$VOID_IMAGEN" && break
		[ "$intento" = 4 ] && exit 1
		sleep $((intento * 10))
	done
fi

read -r -a extra <<< "${VOID_DOCKER_EXTRA:-}"
exec docker run --rm --privileged \
	-v /dev:/dev \
	-v "$RAIZ:/w" -w /w \
	-e CI=true -e PULSO_VOID_PACKAGES_REV \
	"${extra[@]}" \
	"$VOID_IMAGEN" "$@"
