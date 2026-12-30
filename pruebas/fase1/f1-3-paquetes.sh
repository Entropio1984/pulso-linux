#!/bin/bash
# F1-3: los paquetes propios de Pulso en un Void limpio, con base-files ya
# instalado. Mira que ningún archivo sea de otro paquete (ni de los
# instalados ni de ninguno de Void), que no queden enlaces rotos, que
# "xbps-pkgdb -a" no se queje y que el nombre del sistema y el fondo sigan
# siendo los de Pulso después de actualizar los paquetes de Void que los
# traen.
#
# Corre como root en un contenedor de Void recién preparado con
#   sh ci/preparar-void.sh bash python3 git xtools tar zstd
# Uso: bash pruebas/fase1/f1-3-paquetes.sh CARPETA
#      (con los .xbps que compiló la CI, en cualquier subcarpeta)
set -uo pipefail

# shellcheck source=../fase0/comun.sh
. "$(cd "$(dirname "$0")" && pwd)/../fase0/comun.sh"
iniciar_prueba f1-3

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
REPO=$T/repo
mkdir "$REPO"
find "$1" -name 'pulso-*.xbps' -exec cp -n {} "$REPO/" \;
xbps-rindex -a "$REPO"/*.xbps > /dev/null
# Antes que los de Void y que el 00-pulso.conf que trae pulso-base, que
# apunta a lo publicado.
echo "repository=$REPO" > /etc/xbps.d/0-prueba.conf
PROPIOS="pulso-grub pulso-plymouth pulso-base pulso-icon-theme pulso-artwork pulso-desktop-xfce pulso-calamares pulso-live"

instalar() {
	xbps-install -y "$@" > "$T/instalar" 2>&1 </dev/null || {
		tail -n 60 "$T/instalar"
		return 1
	}
}
sin_quejas() { # TEXTO
	if xbps-pkgdb -a > "$T/pkgdb" 2>&1 && [ ! -s "$T/pkgdb" ]; then
		pasa "$1"
	else
		cat "$T/pkgdb"
		falla "$1: $(head -n 3 "$T/pkgdb" | tr '\n' ' ')"
	fi
}
nombre() { sed -n 's/^PRETTY_NAME=//p' /etc/os-release | tr -d '"'; }
es_pulso() { # TEXTO
	if [ "$(nombre)" = "Pulso Linux" ] && grep -q '^ID=pulso$' /etc/os-release && grep -q '^Pulso Linux' /etc/issue; then
		pasa "$1"
	else
		falla "$1: os-release dice \"$(nombre)\" e issue \"$(head -n 1 /etc/issue)\""
	fi
}

# actualizar PAQUETE: a su próxima versión, que es el mismo con otro número.
actualizar() {
	local p=$1 de arq conf r=$T/raiz-$1
	de=$(xbps-query -R -p repository "$p") arq=$(xbps-query -R -p architecture "$p")
	conf=$(xbps-query -R -p conf_files "$p" | tr '\n' ' ')
	mkdir "$r"
	(
		set -e
		archivo=$de/$(xbps-query -R -p pkgver "$p").$arq.xbps
		case $de in
			/*) cp "$archivo" "$r.xbps" ;;
			*) xbps-fetch -o "$r.xbps" "$archivo" ;;
		esac
		tar --zstd -xf "$r.xbps" -C "$r"
		rm -f "$r/props.plist" "$r/files.plist"
		cd "$REPO"
		xbps-create -A "$arq" -n "$p-999.0_1" -s "la próxima versión" ${conf:+--config-files "$conf"} "$r"
		xbps-rindex -a "$p-999.0_1.$arq.xbps"
		xbps-install -yu "$p"
	) > "$T/actualizar" 2>&1 </dev/null
	if [ "$(xbps-query -p pkgver "$p")" != "$p-999.0_1" ]; then
		tail -n 30 "$T/actualizar"
		falla "no se pudo simular la actualización de $p"
		return 1
	fi
}

# --- pulso-base solo ------------------------------------------------------------
dato "$(xbps-query -p pkgver base-files), antes de instalar: $(nombre)"
instalar pulso-base || { falla "pulso-base no se pudo instalar"; terminar_prueba; }
pasa "pulso-base se instala en un Void limpio ($(grep -c ': installed successfully' "$T/instalar") paquetes nuevos)"
es_pulso "el sistema se llama Pulso Linux"
sin_quejas "xbps-pkgdb -a sin quejas"

instalar -f base-files
es_pulso "el nombre sigue después de reinstalar base-files"

if actualizar base-files; then
	grep -q '^NAME="*Void' "$T/raiz-base-files/usr/lib/os-release" ||
		dudosa "el os-release de base-files ya no dice Void: actualizarlo no demuestra nada"
	es_pulso "el nombre sigue después de actualizar base-files"
	sin_quejas "xbps-pkgdb -a sin quejas después de actualizar base-files"
fi

# Un ajuste cambiado a mano se queda como está.
sed -i 's/^ZRAM_TAMANO=.*/ZRAM_TAMANO=75/' /etc/pulso/memoria.conf
instalar -f pulso-base
if grep -q '^ZRAM_TAMANO=75$' /etc/pulso/memoria.conf; then
	pasa "reinstalar pulso-base respeta /etc/pulso/memoria.conf"
else
	falla "reinstalar pulso-base pisó /etc/pulso/memoria.conf"
fi

# La pantalla de arranque es la de Pulso, salvo que la persona elija otra.
tema() { sed -n 's/^[[:space:]]*Theme[[:space:]]*=//p' /etc/plymouth/plymouthd.conf; }
if [ "$(tema)" = pulso ] && [ -e /usr/share/plymouth/themes/pulso/pulso.plymouth ]; then
	pasa "Plymouth usa el tema de Pulso"
else
	falla "el tema de Plymouth quedó en \"$(tema)\""
fi
sed -i 's/^Theme=.*/Theme=spinner/' /etc/plymouth/plymouthd.conf
instalar -f plymouth pulso-plymouth
if [ "$(tema)" = spinner ]; then
	pasa "reinstalar plymouth y pulso-plymouth respeta el tema que eligió la persona"
else
	falla "reinstalar plymouth y pulso-plymouth cambió el tema a \"$(tema)\""
fi

# --- todos ----------------------------------------------------------------------
# shellcheck disable=SC2086 # una lista
instalar $PROPIOS || { falla "no se pudieron instalar todos los paquetes de Pulso"; terminar_prueba; }
pasa "los demás paquetes de Pulso se instalan juntos"
sin_quejas "xbps-pkgdb -a sin quejas con todos"

# Lo que /run/pulso tiene desde la etapa 1 de cualquier arranque. Los
# enlaces "supervise" apuntan a carpetas que crea runit.
/usr/libexec/pulso/video
mapfile -t recorte < <(sed -n 's/^noextract=//p' /etc/xbps.d/10-pulso-trim.conf)
recortado() { # ARCHIVO: es de los que Pulso no guarda en el disco (los manuales)
	local patron
	for patron in "${recorte[@]}"; do
		# shellcheck disable=SC2053 # es un patrón
		[[ $1 != $patron ]] || return 0
	done
	return 1
}
for p in $PROPIOS; do
	xbps-query -f "$p" | sed 's/ -> .*//' > "$T/$p"
	rotos=$(grep -v '^/etc/sv/.*/supervise$' "$T/$p" |
		while read -r a; do [ -e "$a" ] || recortado "$a" || echo "$a"; done)
	if [ -z "$rotos" ]; then
		pasa "$p: ningún enlace roto ni archivo que falte ($(wc -l < "$T/$p"))"
	else
		echo "$rotos"
		falla "$p: no existen $(echo "$rotos" | head -n 5 | tr '\n' ' ')"
	fi
done

# Las variables con las que pulso-zram le habla a zramen.
while read -r v; do
	grep -q "${v%=}" "$(command -v zramen)" || falla "zramen ya no conoce ${v%=}"
done < <(grep -o 'ZRAM_[A-Z_]*=' /etc/sv/pulso-zram/run)

# El fondo: XFCE usa este archivo cuando nadie eligió otro.
fondo=/usr/share/backgrounds/xfce/xfce-x.svg
if ! grep -q -F "$fondo" /usr/bin/xfdesktop; then
	falla "el xfdesktop de Void ya no usa $fondo como fondo de fábrica"
elif actualizar xfdesktop && [ "$(readlink -f "$fondo")" = /usr/share/backgrounds/pulso/pulso.jpg ]; then
	pasa "el fondo de fábrica es el de Pulso, y sigue después de actualizar xfdesktop"
else
	falla "el fondo de fábrica quedó en $(readlink -f "$fondo")"
fi
sin_quejas "xbps-pkgdb -a sin quejas después de actualizar xfdesktop"

for lista in /usr/share/pulso/servicios/*; do
	while read -r s; do
		[ -x "/etc/sv/$s/run" ] || falla "${lista##*/} pide el servicio $s, que no existe"
	done < "$lista"
done
pasa "servicios que arrancan: $(cat /usr/share/pulso/servicios/* | tr '\n' ' ')"

# --- archivos de otros paquetes ---------------------------------------------------
# De los instalados, y de todo lo que publica Void (la lista de xlocate).
xbps-query -l | awk '{ print $2 }' | while read -r pv; do
	xbps-query -f "$pv" | sed "s|^|$pv:|"
done > "$T/de-quien"
if xlocate -S > "$T/xlocate" 2>&1; then
	# Los iconos están en una carpeta propia: basta con buscar la carpeta.
	{ for p in $PROPIOS; do cat "$T/$p"; done | grep -v '^/usr/share/icons/Pulso/'
	  echo /usr/share/icons/Pulso/; } > "$T/buscar"
	en_void() { git -C "${XDG_CACHE_HOME:-$HOME/.cache}/xlocate.git" grep "$@" @; }
	en_void -F -f "$T/buscar" | sed 's/^@://' >> "$T/de-quien"
	donde="instalados y todo Void"
	# Un nombre mal escrito en mimeapps.list no da ningún error.
	while read -r d; do
		en_void -q "/usr/share/applications/$d\$" || falla "ningún programa de Void trae $d (mimeapps.list)"
	done < <(sed -n 's/^.*=//p' /etc/xdg/pulso/xfce-mimeapps.list | sort -u)
else
	cat "$T/xlocate"
	dudosa "no se pudo bajar la lista de archivos de todo Void"
	donde="solo los $(xbps-query -l | wc -l) instalados"
fi
# shellcheck disable=SC2086 # una lista
if python3 -I - "$T" $PROPIOS <<'PY'
import sys
carpeta, *propios = sys.argv[1:]
de = {}
for p in propios:
    with open(f"{carpeta}/{p}", encoding="utf-8") as f:
        de.update((ruta.rstrip("\n"), p) for ruta in f)
choques = set()
with open(f"{carpeta}/de-quien", encoding="utf-8", errors="replace") as f:
    for linea in f:
        pkgver, ruta = linea.rstrip("\n").split(":", 1)
        ruta = ruta.split(" -> ")[0]
        if ruta in de and pkgver.rsplit("-", 1)[0] != de[ruta]:
            choques.add(f"{ruta}: de {de[ruta]} y de {pkgver}")
print("\n".join(sorted(choques)))
sys.exit(1 if choques else 0)
PY
then
	pasa "ningún archivo de Pulso es de otro paquete ($donde)"
else
	falla "hay archivos de Pulso que también son de otro paquete (lista arriba)"
fi

terminar_prueba
