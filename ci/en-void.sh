#!/bin/bash
# Corre un comando dentro del contenedor de Void de config.env, con el
# repositorio montado en /w. Se usa desde los pasos de GitHub Actions
# (en el anfitrión) para poder liberar disco antes y subir artefactos
# después sin depender de Node dentro del contenedor.
#
# Uso: ci/en-void.sh comando [argumento ...]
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

exec docker run --rm --privileged \
	-v /dev:/dev \
	-v "$RAIZ:/w" -w /w \
	-e CI=true \
	"$VOID_IMAGEN" "$@"
