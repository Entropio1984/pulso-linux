#!/bin/bash
# Instala todos los paquetes de un repositorio publicado en un Void limpio,
# como lo haría un equipo con Pulso: la clave puesta de antemano, el
# repositorio primero (00-pulso.conf) y xbps con la entrada cerrada.
#
# Corre dentro del contenedor de Void. Lo usan f1-2-release.sh (Release de
# pruebas), el flujo "Publicar paquetes" (recién publicado) y la revisión
# semanal (lo publicado contra el Void de hoy).
#
# Requiere: sh ci/preparar-void.sh bash python3 openssl curl \
#             void-repo-nonfree void-repo-multilib void-repo-multilib-nonfree
# Uso: bash pruebas/fase1/instalar-publicado.sh DIRECCIÓN CLAVE_PÚBLICA
set -uo pipefail

RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
URL=$1 CLAVE=$2
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

echo "repository=$URL" > /etc/xbps.d/00-pulso.conf
python3 "$RAIZ/repo/clave-plist.py" "$CLAVE" /var/db/xbps/keys

# xbps termina en 0 aunque falte un índice: se mira lo que escribe.
for intento in 1 2 3 4; do
	xbps-install -S < /dev/null > "$T/sync" 2>&1
	grep -q 'ERROR: \[reposync\]' "$T/sync" || break
	grep ERROR "$T/sync"
	[ "$intento" -lt 4 ] || exit 1
	sleep 5
done

curl -fsSL --retry 5 --retry-all-errors "$URL/publicado.json" > "$T/publicado.json" || exit 1
python3 - "$T/publicado.json" > "$T/lista" <<'PY'
import json, os, re, sys
for d in json.load(open(sys.argv[1], encoding="utf-8")).values():
    for a in d["archivos"]:
        m = re.match(r"(.+)-([^-]+_[0-9]+)\.[^.]+\.xbps$", os.path.basename(a))
        print(m[1], f"{m[1]}-{m[2]}")
PY
cut -d' ' -f1 "$T/lista" | sort > "$T/nombres"
echo "Se instalan: $(tr '\n' ' ' < "$T/nombres")"
if ! xargs xbps-install -y < "$T/nombres" > "$T/instalar" 2>&1; then
	tail -n 60 "$T/instalar"
	echo "No se pudo instalar todo" >&2
	exit 1
fi

mal=0
while read -r nombre pkgver; do
	tiene=$(xbps-query -p pkgver "$nombre") de=$(xbps-query -p repository "$nombre")
	if [ "$tiene" != "$pkgver" ] || [ "$de" != "$URL" ]; then
		echo "$nombre: se instaló $tiene desde $de; se esperaba $pkgver desde $URL" >&2
		mal=1
	fi
done < "$T/lista"
if ! xbps-pkgdb -a > "$T/pkgdb" 2>&1; then
	cat "$T/pkgdb"
	mal=1
fi
[ "$mal" -eq 0 ] || exit 1
echo "Instalados desde $URL: $(wc -l < "$T/nombres") paquetes, sin quejas de xbps-pkgdb"
