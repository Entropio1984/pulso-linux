#!/bin/bash
# F1-2, segunda parte: publica en una Release de verdad (repo-pruebas) los
# paquetes que compiló la CI, y mira qué ve un equipo con Void: si se
# instala todo desde la dirección pública, si le llegan las versiones
# nuevas, cuánto tiempo falta el índice durante el cambio y cuánto tarda en
# verse cada publicación.
#
# Usa los mismos programas que el flujo "Publicar paquetes" y en el mismo
# orden (plan.py juntar, firmar.sh, publicar.py), con una clave de un solo
# uso. La novedad de cada publicación es un paquete chico hecho acá.
#
# Corre en el anfitrión de GitHub Actions (necesita docker y openssl), con
# un GITHUB_TOKEN que pueda escribir en las Releases.
# Uso: bash pruebas/fase1/f1-2-release.sh CARPETA
#      (una subcarpeta por plantilla, con su plantilla.json)
set -uo pipefail

# shellcheck source=../fase0/comun.sh
. "$(cd "$(dirname "$0")" && pwd)/../fase0/comun.sh"
iniciar_prueba f1-2-release

PAQUETES=$1
E=repo-pruebas
S=$RAIZ/salida/publicaciones
URL=${GITHUB_SERVER_URL:-https://github.com}/$GITHUB_REPOSITORY/releases/download/$E
N=pulso-prueba-publicacion
publicar() { python3 "$RAIZ/repo/publicar.py" "$@"; }

T=$(mktemp -d)
terminar() {
	kill "${VIGIA:-}" 2>/dev/null
	docker rm -f equipo >/dev/null 2>&1
	rm -rf "$T"
	# La Release queda, pero vacía: así no se crea una en cada corrida.
	publicar vaciar "$E"
}
trap terminar EXIT
fatal() {
	falla "$*"
	terminar_prueba
}

# --- clave de un solo uso y paquetes --------------------------------------------
FRASE="$(openssl rand -hex 12) con espacios"
printf '%s\n%s\n' "$FRASE" "$FRASE" | sh "$RAIZ/repo/crear-clave.sh" "$T/clave" >/dev/null 2>&1 || fatal "no se pudo crear la clave"
rm -rf "$S"
mkdir -p "$S"
cp "$T/clave/pulso.pub.pem" "$S/"

# novedad CARPETA VERSIÓN CONTENIDO: el paquete chico, con su plantilla.json.
novedad() {
	mkdir -p "$S/$1/nuevos/$N" "$S/hacer/usr/share/$N"
	echo "$2 $3" > "$S/hacer/usr/share/$N/version"
	"$RAIZ/ci/en-void.sh" sh -c "cd salida/publicaciones/$1/nuevos/$N &&
		xbps-create -q -A noarch -n $N-$2 -s 'Prueba de publicación' /w/salida/publicaciones/hacer" &&
		python3 - "$S/$1/nuevos/$N" "$N" "$2" <<'PY'
import hashlib, json, os, sys
carpeta, nombre, version = sys.argv[1:]
a = f"{nombre}-{version}.noarch.xbps"
suma = hashlib.sha256(open(os.path.join(carpeta, a), "rb").read()).hexdigest()
json.dump({"paquete": nombre, "version": version, "huella": "prueba", "archivos": {a: suma}},
          open(os.path.join(carpeta, "plantilla.json"), "w"))
PY
}
for x in 1:1_1:primera 2:2_1:segunda 3:3_1:tercera repetida:3_1:cambiada; do
	IFS=: read -r carpeta version contenido <<< "$x"
	novedad "$carpeta" "$version" "$contenido" || fatal "no se pudo hacer el paquete de prueba $version"
done
cp -a "$PAQUETES"/. "$S/1/nuevos/"

# firmada CARPETA [ESTADO]: agrega lo nuevo a lo publicado y queda en
# CARPETA/repo. Con ESTADO usa esa lectura de lo publicado, no la de ahora.
firmada() {
	local estado=${2:-$S/$1/publicado}
	[ $# -eq 2 ] || publicar estado "$E" "$estado" || return 1
	python3 "$RAIZ/repo/plan.py" juntar "$S/$1" --publicado "$estado/publicado.json" &&
		PULSO_CLAVE=$(cat "$T/clave/pulso.pem") XBPS_PASSPHRASE=$FRASE \
			bash "$RAIZ/repo/firmar.sh" "$S/$1" "$S/$1/repo" "$S/pulso.pub.pem"
}

# --- un equipo con Void, encendido durante toda la prueba -------------------------
VOID_DOCKER_EXTRA="-d --name equipo" "$RAIZ/ci/en-void.sh" sleep 3600 >/dev/null || fatal "no arrancó el equipo de prueba"
equipo() { docker exec equipo "$@" < /dev/null; }
equipo sh ci/preparar-void.sh bash python3 openssl void-repo-nonfree void-repo-multilib void-repo-multilib-nonfree > "$DIR_PRUEBA/equipo.log" 2>&1 || {
	tail -n 30 "$DIR_PRUEBA/equipo.log"
	fatal "no se pudo preparar el equipo de prueba"
}

# sincronizar PUBLICACIÓN QUÉ: hasta que el equipo tenga ese índice.
sincronizar() {
	local tardo
	tardo=$(equipo sh pruebas/fase1/sincronizar.sh "salida/publicaciones/$1/repo/x86_64-repodata") || return 1
	dato "$2: $tardo"
}
version_instalada() { equipo xbps-query -p pkgver "$N" 2>/dev/null; }

# --- primera publicación, con todos los paquetes ----------------------------------
publicar vaciar "$E"
# Alguien pide el índice antes de que exista: GitHub se acuerda de que no estaba.
curl -sS -o /dev/null -w 'antes de publicar, el índice da %{http_code}\n' "$URL/x86_64-repodata"
if firmada 1 && publicar publicar "$E" "$S/1/repo"; then
	pasa "la primera publicación se firma sin red, termina y se ve en la dirección pública"
else
	fatal "la primera publicación no terminó"
fi

if equipo bash pruebas/fase1/instalar-publicado.sh "$URL" salida/publicaciones/pulso.pub.pem salida/publicaciones/1/repo; then
	pasa "todos los paquetes se instalan desde la Release en un Void limpio, sin preguntar por la clave, y xbps-pkgdb no se queja"
else
	falla "no se pudo instalar todo desde la Release"
fi

# Retomar una descarga cortada: GitHub tiene que aceptar pedir una parte.
uno=$(find "$S/1/repo" -name '*.xbps' -printf '%s %f\n' | sort -n | tail -n 1 | cut -d' ' -f2)
codigo=$(curl -sSL -r 1000- -o "$T/parte" -w '%{http_code}' "$URL/$uno")
if [ "$codigo" = 206 ] && tail -c +1001 "$S/1/repo/$uno" | cmp -s - "$T/parte"; then
	pasa "GitHub acepta retomar una descarga a la mitad ($uno)"
else
	falla "GitHub contestó $codigo al pedir una parte de $uno"
fi

# --- dos publicaciones más, con el índice vigilado --------------------------------
for n in 2 3; do
	firmada "$n" || fatal "no se pudo firmar la publicación $n"
	python3 "$RAIZ/pruebas/fase1/vigilar-indice.py" "$URL/x86_64-repodata" "$DIR_PRUEBA/vigia-$n.json" > "$DIR_PRUEBA/vigia-$n.txt" &
	VIGIA=$!
	sleep 2
	publicar publicar "$E" "$S/$n/repo"
	estado=$?
	sleep 3
	kill "$VIGIA"
	wait "$VIGIA"
	cat "$DIR_PRUEBA/vigia-$n.json"
	dato "publicación $n: $(cat "$DIR_PRUEBA/vigia-$n.txt")"
	hueco=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["hueco"])' "$DIR_PRUEBA/vigia-$n.json")
	if [ "$estado" -eq 0 ] && python3 -c 'import sys; sys.exit(float(sys.argv[1]) >= 5)' "$hueco"; then
		pasa "publicación $n: el índice cambia y falta menos que lo que espera el actualizador entre dos intentos (5 s)"
	else
		falla "publicación $n: código $estado, hueco de $hueco s"
	fi
	sincronizar "$n" "publicación $n" && equipo xbps-install -uy "$N" > "$DIR_PRUEBA/actualizar-$n.log" 2>&1
	if [ "$(version_instalada)" = "$N-${n}_1" ]; then
		pasa "publicación $n: al equipo le llega la versión nueva"
	else
		cat "$DIR_PRUEBA/actualizar-$n.log"
		falla "publicación $n: el equipo quedó en $(version_instalada)"
	fi
done
# Lo que no cambió sigue en el índice, aunque solo se firmó la novedad.
if [ "$(equipo xbps-query -i --repository="$URL" -Rs '' | wc -l)" = "$(find "$S/1/repo" -name '*.xbps' | wc -l)" ]; then
	pasa "después de publicar solo la novedad, los demás paquetes siguen en el índice"
else
	falla "al publicar solo la novedad se perdieron paquetes del índice"
fi

# --- lo que se tiene que rechazar, y volver atrás -----------------------------------
# Con lo publicado antes de la 3, firmar.sh no sabe que esa versión ya existe
# (si lo sabe, la rechaza él: F1-1). Acá se mira que publicar.py también.
firmada repetida "$S/3/publicado" || fatal "no se pudo firmar la repetida"
if publicar publicar "$E" "$S/repetida/repo"; then
	falla "aceptó la misma versión con otro contenido"
elif publicar estado "$E" "$S/despues" && cmp "$S/despues/x86_64-repodata" "$S/3/repo/x86_64-repodata"; then
	pasa "la misma versión con otro contenido se rechaza y el índice queda igual"
else
	falla "se rechazó, pero el índice cambió"
fi

if publicar volver "$E" && sincronizar 2 volver &&
	[ "$(equipo xbps-query -R -p pkgver "$N")" = "$N-2_1" ]; then
	pasa "volver deja el índice de la publicación anterior y el equipo lo ve"
else
	falla "volver no dejó el índice anterior"
fi

terminar_prueba
