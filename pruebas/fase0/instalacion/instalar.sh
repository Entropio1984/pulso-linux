#!/bin/bash
# Fase 0, segunda parte: instala Pulso con Calamares en un disco de prueba,
# sin pantalla (Xvfb), y revisa el resultado desde afuera.
#
# Cubre la parte de la instalación de F0-2 (Calamares completo y la
# --post-copia), F0-3 (machine-id), F0-4 (resolv.conf devuelto), F0-5
# (barra de avance), F0-6 (ganchos) y F0-11/F0-16 (lo que GRUB, dracut y
# Plymouth dejan en el disco). Los arranques los prueba qemu-instalado.py,
# fuera del contenedor.
#
# Corre como root en el contenedor de Void, con /run/udev del anfitrión:
#   VOID_DOCKER_EXTRA="-v /run/udev:/run/udev:ro" ci/en-void.sh \
#     sh -c 'sh ci/preparar-void.sh bash && bash pruebas/fase0/instalacion/instalar.sh luks'
# Necesita la ISO de la fase 0 en salida/iso y pulso-calamares en
# salida/void-packages/hostdir/binpkgs (artefactos de los otros trabajos).
#
# Uso: instalar.sh ext4|luks
# Deja: salida/instalacion/disco.img (para QEMU), calamares.log,
# capturas/, maquina.txt (si el machine-id es válido), arrancable (si
# Calamares terminó bien: la CI solo arranca el disco entonces) y
# salida/pruebas/instalacion-ESQUEMA/.
set -uo pipefail
ESQUEMA=${1:?uso: instalar.sh ext4|luks}
case $ESQUEMA in ext4 | luks) ;; *) echo "esquema desconocido: $ESQUEMA" >&2; exit 2 ;; esac
RAIZ=$(cd "$(dirname "$0")/../../.." && pwd)
# shellcheck source=../comun.sh
. "$RAIZ/pruebas/fase0/comun.sh"
iniciar_prueba "instalacion-$ESQUEMA"

I=$RAIZ/pruebas/fase0/instalacion
S=$RAIZ/salida/instalacion
P=$S/preparado
BIN=$RAIZ/salida/void-packages/hostdir/binpkgs
ISO=$RAIZ/salida/iso/pulso-fase0-x86_64.iso
CONF=/run/pulso/calamares
# La clave de la prueba lleva ñ y @, que en el teclado latinoamericano
# están en otras teclas que en el de EE. UU. (y @ va con AltGr).
CLAVE='pulso-ñ@2026'
RESPALDO='pulso2026'
mkdir -p "$S/capturas" /run/pulso
# cryptsetup (device-mapper) espera a que udev confirme cada dispositivo
# nuevo con un semáforo. /run/udev es el del runner, así que cree que hay
# udev, pero la confirmación del udev del runner no llega al semáforo del
# contenedor: "cryptsetup open" esperaba para siempre (la prueba luks
# llegaba al límite de 2 horas). Sin udev, device-mapper crea los nodos
# en /dev él mismo. Vale también para Calamares, que hereda el entorno.
export DM_DISABLE_UDEV=1

seccion() { echo "::group::$*"; }
fin_seccion() { echo "::endgroup::"; }

limpiar() {
	[ -n "${CAPTURAS:-}" ] && kill "$CAPTURAS" 2>/dev/null
	[ -n "${PERSONA:-}" ] && kill "$PERSONA" 2>/dev/null
	[ -n "${CALAMARES:-}" ] && kill "$CALAMARES" 2>/dev/null
	[ -n "${XVFB:-}" ] && kill "$XVFB" 2>/dev/null
	for m in /run/pulso/destino/boot/efi /run/pulso/destino/boot /run/pulso/destino \
		/run/rootfsbase /run/pulso/sq /run/pulso/iso; do
		mountpoint -q "$m" && umount -l "$m"
	done
	for d in /dev/mapper/luks-* /dev/mapper/pulso-revision; do
		[ -e "$d" ] && timeout 60 cryptsetup close "${d##*/}" 2>/dev/null
	done
	[ -n "${DISCO:-}" ] && losetup -d "$DISCO" 2>/dev/null
	true
}
trap limpiar EXIT

# --- Paquetes del contenedor ---------------------------------------------------
seccion "Paquetes"
paquetes="pulso-calamares xorg-server-xvfb xauth setxkbmap xkbcomp xcb-util-cursor xdotool
	dejavu-fonts-ttf ImageMagick python3-Pillow python3-numpy rsync cryptsetup e2fsprogs dosfstools
	util-linux procps-ng glibc-locales"
# shellcheck disable=SC2086
if ! xbps-install -y -R "$BIN" $paquetes > /tmp/paquetes.txt 2>&1; then
	cat /tmp/paquetes.txt
	falla "no se pudieron instalar Calamares y lo necesario para la prueba"
	terminar_prueba
fi
tail -n 3 /tmp/paquetes.txt
fin_seccion
dato "pulso-calamares: $(xbps-query -p pkgver pulso-calamares)"

# --- La live como la ve Calamares: /run/rootfsbase -----------------------------
mkdir -p /run/pulso/iso /run/pulso/sq /run/rootfsbase
if ! { mount -o loop,ro "$ISO" /run/pulso/iso &&
	mount -o loop,ro /run/pulso/iso/LiveOS/squashfs.img /run/pulso/sq &&
	mount -o loop,ro /run/pulso/sq/LiveOS/rootfs.img /run/rootfsbase; }; then
	falla "no se pudo montar la raíz de la live desde la ISO"
	terminar_prueba
fi
LIVE_ID=$(cat /run/rootfsbase/etc/machine-id 2>/dev/null)
dato "raíz de la live: $(df -h --output=used /run/rootfsbase | tail -n 1 | tr -d ' ') usados; machine-id en la imagen: ${LIVE_ID:-(vacío)}"
dato "kernels en la live: $(ls /run/rootfsbase/usr/lib/modules | tr '\n' ' ')"

# --- Disco de prueba ---------------------------------------------------------
rm -f "$S/disco.img" "$S/maquina.txt" "$S/arrancable"
truncate -s 16G "$S/disco.img"
DISCO=$(losetup -f -P --show "$S/disco.img") || { falla "no se pudo crear el loop del disco"; terminar_prueba; }
dato "disco de prueba: 16 GiB en $DISCO, esquema $ESQUEMA"

# --- Configuración de Calamares -------------------------------------------------
# -c CARPETA reemplaza /usr/share/calamares entero: se copia lo instalado
# (branding, qml) y encima la configuración de la prueba.
rm -rf "$CONF"
mkdir -p "$CONF/modules"
cp -a /usr/share/calamares/. "$CONF/"
cp "$I/calamares/settings.conf" "$CONF/"
cp "$I"/calamares/modules/*.conf "$CONF/modules/"
# El "partition" de la prueba (calamares/modulos/partition) lee esto.
cat > "$CONF/modules/partition.conf" <<EOF
---
disco: "$DISCO"
esquema: "$ESQUEMA"
clave: "$CLAVE"
respaldo: "$RESPALDO"
EOF
[ -f "$CONF/branding/default/branding.desc" ] || falla "pulso-calamares no trae el branding default"
[ -d "$CONF/qml" ] || dato "pulso-calamares no trae qml/"
[ -f /usr/lib/calamares/modules/finished/module.desc ] ||
	falla "pulso-calamares no trae el módulo finished (la pantalla final; sin ella Calamares no se cierra solo)"

# --- Lo que la --post-copia de prueba copia al destino ---------------------------
rm -rf "$P"
mkdir -p "$P/xbps.d" "$P/plymouth/pulso-prueba" "$P/dkms" "$P/dracut"
cp "$I"/destino/*.sh "$I/destino/agente-run" "$I/destino/pulso-grub-install-prueba" "$P/"
cp -R "$I/destino/dkms/pulso-prueba-1.0" "$P/dkms/"
cp -R "$I/destino/dracut/99pulsoprueba" "$P/dracut/"
cp /etc/xbps.d/*.conf "$P/xbps.d/"
# El tema de Plymouth con el isotipo (generar.py escribe también el .script).
python3 -I "$I/plymouth/generar.py" "$RAIZ/marca/isotipo.png" "$P/plymouth/pulso-prueba" ||
	falla "no se pudieron dibujar las imágenes del tema de Plymouth"
cp "$I/plymouth/pulso-prueba.plymouth" "$P/plymouth/pulso-prueba/"
dato "tema de Plymouth: $(du -sk "$P/plymouth/pulso-prueba" | cut -f1) KiB en $(find "$P/plymouth/pulso-prueba" -type f | wc -l) archivos"
chmod 755 "$I/post-copia-anfitrion.sh"

# --- Pantalla virtual y capturas -----------------------------------------------
export DISPLAY=:5
# -noreset: sin eso Xvfb se reinicia cuando se va su último cliente y
# pierde la distribución de teclado que acaba de poner setxkbmap (pasó en
# la primera corrida: Calamares vio "us").
Xvfb :5 -screen 0 1280x800x24 -br -nolisten tcp -noreset > "$S/xvfb.log" 2>&1 &
XVFB=$!
for _ in $(seq 50); do [ -e /tmp/.X11-unix/X5 ] && break; sleep 0.2; done
# La pantalla de teclado de Calamares toma la distribución que tiene X, y
# de ahí sale el teclado de la consola del destino (la-latin1), con el
# que la prueba de arranque escribe la clave de LUKS.
setxkbmap latam
teclado_x=$(setxkbmap -query | tr -s ' ' | tr '\n' ' ')
dato "teclado de X para Calamares: $teclado_x"
[[ $teclado_x == *"layout: latam "* ]] ||
	falla "X no quedó con el teclado latinoamericano: Calamares va a configurar otro"
# Una captura cada 2 s; las que se sacan mientras la persona recorre las
# pantallas llevan "-pa", y las de la --post-copia, "-pc" (sirven para ver
# la barra durante DKMS, F0-5).
(
	while :; do
		t=$(date +%s)
		s=
		[ -e "$S/persona.activa" ] && s=-pa
		pgrep -f 'pulso-prueba/post-copia.sh' >/dev/null && s=-pc
		magick import -display :5 -window root "$S/capturas/$t$s.png" 2>/dev/null
		sleep 2
	done
) &
CAPTURAS=$!

# --- Calamares -------------------------------------------------------------------
LOG=/root/.cache/calamares/session.log
rm -f "$LOG"
inicio=$(date +%s)
# Sin OpenGL en el contenedor: QtQuick (la presentación) dibuja por software.
LANG=es_ES.UTF-8 QT_QPA_PLATFORM=xcb QT_QUICK_BACKEND=software \
	calamares -D6 -c "$CONF" > "$S/calamares-salida.txt" 2>&1 &
CALAMARES=$!

# La persona: las pantallas de idioma, teclado y usuario ya vienen llenas
# (sus .conf), así que alcanza con apretar el botón de avanzar de cada
# una con su atajo, una sola vez y mirando que la pantalla cambie:
# - idioma: "&Next". Calamares crea los botones con un texto sin traducir
#   y recién los traduce al pasar de pantalla (en la primera corrida se
#   vio "Back / Next / Cancel" en inglés). Si no avanza, "&Siguiente".
# - teclado: "&Siguiente" (Alt+S).
# - usuario: "&Instalar" (Alt+I), porque después viene la instalación.
# Un atajo que no corresponde a ningún botón no se pierde: Qt se lo da al
# campo que tiene el foco como si fuera una letra (Alt+I en la lista de
# regiones eligió "Indian" y la zona quedó en Madagascar; en un campo de
# texto, escribe la letra). Por eso nada de apretar teclas a ciegas: en
# idioma las dos letras de prueba no eligen ninguna región; en las otras
# pantallas hay un solo intento.
ventana_calamares() {
	local c ancho
	for c in $(xdotool search --onlyvisible --pid "$CALAMARES" 2>/dev/null); do
		ancho=$(xdotool getwindowgeometry "$c" 2>/dev/null | sed -n 's/.*Geometry: \([0-9]*\)x.*/\1/p')
		if [ "${ancho:-0}" -ge 800 ]; then echo "$c"; return 0; fi
	done
	return 1
}
cambio_de_pantalla() { # ANTES DESPUÉS -> píxeles distintos (999999 si cambió el tamaño)
	python3 -I - "$1" "$2" <<'EOF'
import sys
from PIL import Image, ImageChops
a, b = (Image.open(f).convert("RGB") for f in sys.argv[1:3])
if a.size != b.size:
    print(999999)
else:
    # Por canal: dos colores con el mismo brillo también cuentan.
    r, g, b = ImageChops.difference(a, b).split()
    m = ImageChops.lighter(ImageChops.lighter(r, g), b)
    print(m.point(lambda v: 255 if v > 25 else 0).histogram()[255])
EOF
}
persona() {
	local w pagina nombre tecla avanzo distintos
	: > "$S/persona.activa"
	trap 'rm -f "$S/persona.activa"' EXIT
	for _ in $(seq 60); do
		kill -0 "$CALAMARES" 2>/dev/null || return 1
		w=$(ventana_calamares) && break
		sleep 2
	done
	[ -n "$w" ] || { echo "$(date +%T) no apareció la ventana de Calamares" >> "$S/persona.txt"; return 1; }
	sleep 4 # que la primera pantalla termine de armarse
	for pagina in "idioma:alt+n alt+s" "teclado:alt+s" "usuario:alt+i"; do
		nombre=${pagina%%:*}
		avanzo=
		for tecla in ${pagina#*:}; do
			magick import -window "$w" "$S/persona-antes.png" 2>/dev/null
			timeout 5 xdotool windowfocus --sync "$w" 2>/dev/null
			xdotool key "$tecla"
			sleep 4
			magick import -window "$w" "$S/persona-despues.png" 2>/dev/null
			distintos=$(cambio_de_pantalla "$S/persona-antes.png" "$S/persona-despues.png" 2>/dev/null)
			echo "$(date +%T) $nombre: $tecla, $distintos píxeles distintos" >> "$S/persona.txt"
			if [ "${distintos:-0}" -gt 40000 ]; then avanzo=1; break; fi
			# Algo cambió, pero no la pantalla entera: no se aprieta nada más.
			[ "${distintos:-0}" -gt 5000 ] && break
		done
		if [ -z "$avanzo" ]; then
			echo "$(date +%T) $nombre: la pantalla no avanzó" >> "$S/persona.txt"
			return 1
		fi
	done
	return 0
}
: > "$S/persona.txt"
persona &
PERSONA=$!

# Calamares no se cierra solo si falla: muestra el error y espera a que
# alguien lo cierre. Se lo corta al ver el error en el registro, si no
# empieza a instalar en 5 minutos (se quedó en una pantalla), si terminó
# los trabajos y sigue abierto 2 minutos después, si pasa 15 minutos sin
# anotar nada nuevo (la --post-copia escribe cada pocos segundos) o a los
# 50 minutos. "uninhibitSleep" lo escribe la cola de trabajos al terminar
# (JobQueue::finished). La presentación anota "Next slide" cada segundo
# mientras instala: esas líneas no cuentan como algo nuevo (con un
# trabajo colgado, la prueba luks solo se cortaba a los 50 minutos).
estado=sigue
lineas=0
ultima=$inicio
while kill -0 "$CALAMARES" 2>/dev/null; do
	ahora=$(date +%s)
	n=$(grep -avc 'Next slide' "$LOG" 2>/dev/null) || n=0
	if [ "$n" != "$lineas" ]; then
		lineas=$n
		ultima=$ahora
	fi
	callado=$((ahora - ultima))
	if grep -q 'Installation failed:' "$LOG" 2>/dev/null; then
		estado=fallo
	elif grep -q 'STARTUP: failed modules' "$LOG" 2>/dev/null; then
		estado=modulos
	elif [ $((ahora - inicio)) -gt 300 ] && ! grep -q 'Starting job' "$LOG" 2>/dev/null; then
		estado=pantallas
	elif [ "$callado" -gt 120 ] && grep -q 'uninhibitSleep' "$LOG" 2>/dev/null; then
		estado=abierto
	elif [ "$callado" -gt 900 ]; then
		estado=quieto
	elif [ $((ahora - inicio)) -gt 3000 ]; then
		estado=tiempo
	fi
	if [ "$estado" != sigue ]; then
		sleep 8 # que la captura muestre lo que había en la pantalla
		kill "$CALAMARES"
		break
	fi
	sleep 5
done
wait "$CALAMARES"
codigo=$?
CALAMARES=
duracion=$(($(date +%s) - inicio))
kill "$CAPTURAS" "$PERSONA" 2>/dev/null
CAPTURAS=
PERSONA=
rm -f "$S/persona.activa"
cp "$LOG" "$S/calamares.log" 2>/dev/null || : > "$S/calamares.log"
seccion "Registro de Calamares"
cat "$S/calamares.log"
fin_seccion
dato "teclas de la persona: $(tr '\n' ';' < "$S/persona.txt")"

case $estado in
fallo) falla "Calamares terminó con error: $(grep -a -A2 'Installation failed:' "$S/calamares.log" | tr -s ' ' | tr '\n' ' ' | cut -c1-400)" ;;
pantallas) falla "Calamares no empezó a instalar en 5 minutos: se quedó en una pantalla (ver las capturas)" ;;
modulos) falla "Calamares no pudo cargar módulos de la secuencia: $(grep -a -E 'ERROR: (Module|STARTUP)' "$S/calamares.log" | sed 's/.*ERROR: //' | tr '\n' ' ' | cut -c1-400)" ;;
quieto) falla "Calamares pasó 15 minutos sin anotar nada nuevo en su registro; lo último: $(grep -a -v -e '^\s*$' -e 'Next slide' "$S/calamares.log" | tail -n 2 | tr -s ' ' | tr '\n' ' ' | cut -c1-300)" ;;
tiempo) falla "Calamares no terminó en 50 minutos" ;;
abierto)
	# Los trabajos terminaron, umount incluido: el disco sirve para los
	# arranques aunque Calamares no se haya cerrado.
	falla "F0-2: Calamares terminó de instalar pero no se cerró solo (quit-at-end); se lo cerró 2 minutos después"
	date -u +%FT%TZ > "$S/arrancable"
	;;
*)
	if [ "$codigo" = 0 ]; then
		pasa "F0-2: Calamares instaló de punta a punta en $((duracion / 60)) min $((duracion % 60)) s y se cerró solo (quit-at-end)"
		date -u +%FT%TZ > "$S/arrancable"
	else
		falla "Calamares salió con el código $codigo"
	fi
	;;
esac

# Lo que informó la --post-copia: "PULSO-DATO F0-x PASA: ..." son
# comprobaciones; lo demás, datos. Calamares anota lo que dice un trabajo
# de Python entre comillas ([PYTHON JOB]: "..."), con las comillas y las
# barras de adentro escapadas: se las saca.
grep -a 'PULSO-DATO ' "$S/calamares.log" | grep -av 'echo ' |
	sed -e '/\[PYTHON JOB\]: "/{' -e 's/"[[:space:]]*$//' -e 's/\\\(["\\]\)/\1/g' -e '}' \
		-e 's/.*PULSO-DATO //' -e 's/[[:space:]]*$//' |
	awk '!visto[$0]++' > /tmp/datos.txt
while IFS= read -r l; do
	case $l in
	F0-*" NO PASA: "*) falla "${l%% NO PASA: *}: ${l#* NO PASA: }" ;;
	F0-*" PASA: "*) pasa "${l%% PASA: *}: ${l#* PASA: }" ;;
	F0-*" AVISO: "*) dudosa "${l%% AVISO: *}: ${l#* AVISO: }" ;;
	*) dato "$l" ;;
	esac
done < /tmp/datos.txt

# F0-12: el esquema que detectó la --post-copia es el que se instaló.
detectado=$(sed -n 's/^esquema del disco: //p' /tmp/datos.txt | head -n 1)
esperado=ext4
[ "$ESQUEMA" = luks ] && esperado=ext4+luks
if [ "$detectado" = "$esperado" ]; then
	pasa "F0-12: la --post-copia reconoce el esquema instalado ($detectado)"
else
	falla "F0-12: se instaló $esperado y la --post-copia detectó '${detectado:-nada}'"
fi

# F0-5: la barra durante la --post-copia. Cada línea del registro lleva la
# hora; se mide el mayor tiempo sin aviso de avance. Las líneas son como
# las de PULSO-DATO: 2026-12-20 - 08:28:29 [6]: [PYTHON JOB]: "post-copia:
# PULSO-PROGRESO 2 Preparando los repositorios"
python3 -I - "$S/calamares.log" <<'EOF' > /tmp/barra.txt
import re, sys
from datetime import datetime
horas, textos = [], []
rx = re.compile(r'^(\d{4}-\d\d-\d\d) - (\d\d:\d\d:\d\d) \[\d+\]:\s+(?:\[PYTHON JOB\]: ")?'
                r'post-copia: PULSO-PROGRESO (\d+) ?(.*?)"?\s*$')
for linea in open(sys.argv[1], encoding="utf-8", errors="replace"):
    m = rx.match(linea.rstrip("\n"))
    if m:
        horas.append(datetime.fromisoformat(m.group(1) + " " + m.group(2)))
        texto = re.sub(r'\\(["\\])', r"\1", m.group(4))
        textos.append(re.sub(r" \(\d+:\d\d\)$", "", texto))
if len(horas) < 2:
    print("sin datos")
else:
    huecos = [(b - a).total_seconds() for a, b in zip(horas, horas[1:])]
    distintos = list(dict.fromkeys(textos))
    print("{} {:.0f} {:.0f} {}".format(len(horas), max(huecos), (horas[-1] - horas[0]).total_seconds(), len(distintos)))
    for t in distintos:
        print(t)
EOF
read -r avisos hueco total ntextos < /tmp/barra.txt
if [ "$avisos" = "sin" ]; then
	falla "F0-5: no hay líneas PULSO-PROGRESO de la --post-copia en el registro de Calamares"
elif [ "$hueco" -le 10 ]; then
	pasa "F0-5: la --post-copia avisó avance $avisos veces en $total s; nunca pasaron más de $hueco s sin aviso (DKMS incluido)"
else
	falla "F0-5: la barra pasó $hueco s sin avance durante la --post-copia"
fi
dato "F0-5: $ntextos textos distintos para la barra: $(tail -n +2 /tmp/barra.txt | tr '\n' '|' | cut -c1-600)"

# --- El destino, visto desde afuera ---------------------------------------------
# Lo que Calamares haya dejado montado o abierto (umount no cierra LUKS).
findmnt -rn -o TARGET | grep '/calamares-root' | sort -r | while read -r m; do umount -l "$m"; done
for d in /dev/mapper/luks-*; do
	[ -e "$d" ] && timeout 60 cryptsetup close "${d##*/}"
done
D=/run/pulso/destino
mkdir -p "$D"
if [ "$ESQUEMA" = luks ]; then
	RAIZ_DEV=${DISCO}p4
	BOOT_DEV=${DISCO}p3
	if printf '%s' "$CLAVE" | timeout 120 cryptsetup open --key-file=- "$RAIZ_DEV" pulso-revision; then
		pasa "F0-11: la raíz cifrada (LUKS2) abre con la clave de la prueba"
		dato "LUKS: $(cryptsetup luksDump "$RAIZ_DEV" | grep -E '^Version|PBKDF|Cipher:' | sort -u | tr -s ' \t' ' ' | tr '\n' ';')"
		mount /dev/mapper/pulso-revision "$D"
		mount "$BOOT_DEV" "$D/boot"
	else
		falla "F0-11: la raíz cifrada no abre con la clave de la prueba"
	fi
else
	mount "${DISCO}p3" "$D"
fi
mountpoint -q "$D" && mount "${DISCO}p2" "$D/boot/efi"

if mountpoint -q "$D"; then
	seccion "Destino: archivos clave"
	for f in etc/fstab etc/crypttab etc/hostname etc/locale.conf etc/vconsole.conf etc/rc.conf \
		etc/default/grub etc/dracut.conf.d/10-pulso.conf etc/dracut.conf.d/20-pulso-cifrado.conf \
		etc/plymouth/plymouthd.conf boot/grub/grubenv; do
		echo "--- /$f"
		grep -vE '^[[:space:]]*(#|$)' "$D/$f" 2>/dev/null || echo "(no está)"
	done
	ls -la "$D/boot" "$D/boot/efi/EFI"/* 2>&1
	fin_seccion
	# Lo que anotó pulsofinal: shellprocess no deja en el registro la
	# salida de un comando que terminó bien.
	if [ -f "$D/var/log/pulso-prueba-final.txt" ]; then
		while IFS= read -r l; do dato "pulsofinal: $l"; done < "$D/var/log/pulso-prueba-final.txt"
	else
		dato "pulsofinal no dejó datos en /var/log/pulso-prueba-final.txt"
	fi

	# F0-3: machine-id nuevo, distinto del de la live, y el de D-Bus enlazado.
	ID=$(cat "$D/etc/machine-id" 2>/dev/null)
	if grep -qE '^[0-9a-f]{32}$' <<< "$ID" && [ "$ID" != "$LIVE_ID" ]; then
		echo "$ID" > "$S/maquina.txt"
		pasa "F0-3: machine-id nuevo ($ID), distinto del de la imagen de la live"
	else
		falla "F0-3: machine-id inválido o igual al de la live: '$ID'"
	fi
	if [ "$(readlink "$D/var/lib/dbus/machine-id")" = /etc/machine-id ]; then
		pasa "F0-3: /var/lib/dbus/machine-id es un enlace a /etc/machine-id"
	else
		falla "F0-3: /var/lib/dbus/machine-id no es un enlace a /etc/machine-id"
	fi

	# F0-4: resolv.conf como lo dejó la live (sin la copia de la instalación).
	if [ -e "$D/etc/resolv.conf.pulso-marca" ] || [ -e "$D/etc/resolv.conf.pulso-guardado" ]; then
		falla "F0-4: quedaron restos de la copia de resolv.conf en el destino"
	elif cmp -s "$D/etc/resolv.conf" /run/rootfsbase/etc/resolv.conf 2>/dev/null ||
		{ [ ! -e "$D/etc/resolv.conf" ] && [ ! -e /run/rootfsbase/etc/resolv.conf ]; } ||
		[ "$(readlink "$D/etc/resolv.conf")" = "$(readlink /run/rootfsbase/etc/resolv.conf)" ]; then
		pasa "F0-4: /etc/resolv.conf del destino quedó igual que en la imagen de la live"
	else
		falla "F0-4: /etc/resolv.conf del destino no es el de la imagen ($(ls -l "$D/etc/resolv.conf" 2>&1))"
	fi

	# Restos de la live (plan #25b).
	restos=
	for f in usr/sbin/void-installer etc/sudoers.d/99-void-live etc/polkit-1/rules.d/void-live.rules etc/motd; do
		[ -e "$D/$f" ] && restos="$restos /$f"
	done
	grep -q '^anon:' "$D/etc/passwd" && restos="$restos usuario-anon"
	if [ -z "$restos" ]; then
		pasa "F0-2: sin restos de la live en el destino"
	else
		falla "F0-2: restos de la live en el destino:$restos"
	fi
	grep -q '^prueba:' "$D/etc/passwd" && pasa "F0-2: Calamares creó el usuario prueba ($(chroot "$D" id prueba 2>&1))" ||
		falla "F0-2: no está el usuario prueba"

	# F0-11: GRUB para los dos firmwares en el mismo disco.
	[ -f "$D/boot/efi/EFI/pulso/grubx64.efi" ] && [ -f "$D/boot/efi/EFI/BOOT/BOOTX64.EFI" ] &&
		pasa "F0-11: GRUB de UEFI instalado (EFI/pulso y el respaldo EFI/BOOT/BOOTX64.EFI)" ||
		falla "F0-11: falta GRUB de UEFI en la partición EFI ($(find "$D/boot/efi" -type f | tr '\n' ' '))"
	mbr=$(dd if="$DISCO" bs=512 count=1 2>/dev/null | tr -c '[:alnum:]' '.')
	if [[ $mbr == *GRUB* ]]; then
		pasa "F0-11: GRUB de BIOS instalado en el MBR del disco (partición BIOS boot de la GPT)"
	else
		falla "F0-11: no está GRUB en el MBR (BIOS)"
	fi
	grep -q '^saved_entry=gnulinux' "$D/boot/grub/grubenv" 2>/dev/null &&
		pasa "F0-11: grubenv tiene saved_entry ($(sed -n 's/^saved_entry=//p' "$D/boot/grub/grubenv"))" ||
		falla "F0-11: grubenv sin saved_entry"
	# F0-11: sin rd.luks.uuid en la línea del kernel, dracut no pide la
	# clave (la --post-copia lo pone en GRUB_CMDLINE_LINUX).
	if [ "$ESQUEMA" = luks ]; then
		uuid_luks=$(cryptsetup luksUUID "$RAIZ_DEV" 2>/dev/null)
		if [ -n "$uuid_luks" ] && grep -qE "linux.*rd\.luks\.uuid=(luks-)?$uuid_luks" "$D/boot/grub/grub.cfg"; then
			pasa "F0-11: las entradas de GRUB llevan rd.luks.uuid=$uuid_luks (dracut pide la clave de la raíz)"
		else
			falla "F0-11: las entradas de GRUB no llevan rd.luks.uuid de la raíz cifrada (${uuid_luks:-sin UUID}): dracut no pediría la clave"
		fi
	fi
	# F0-2: la etapa 1 de runit monta con "mount -a", en el orden del
	# archivo: cada carpeta tiene que ir después de la que la contiene
	# (/boot antes que /boot/efi). Calamares lo escribe en el orden del
	# disco; la --post-copia lo ordena.
	orden_fstab=$(awk '!/^[[:space:]]*(#|$)/ { printf "%s%s", s, $2; s = " " }' "$D/etc/fstab")
	desorden=$(awk '!/^[[:space:]]*(#|$)/ && $2 ~ /^\// {
		for (i = 1; i <= n; i++)
			if (($2 == "/" && antes[i] != "/") || index(antes[i], $2 "/") == 1)
				printf "%s antes que %s; ", antes[i], $2
		antes[++n] = $2
	}' "$D/etc/fstab")
	if [ -z "$desorden" ]; then
		pasa "F0-2: /etc/fstab monta cada carpeta después de la que la contiene ($orden_fstab)"
	else
		falla "F0-2: /etc/fstab en un orden que la etapa 1 de runit no puede montar: ${desorden%; }"
	fi
	dato "menú de GRUB: $(grep -oE "menuentry '[^']*'" "$D/boot/grub/grub.cfg" | head -n 6 | tr '\n' ' ')"
	dato "cmdline de GRUB: $(grep -m1 -oE 'linux\s+/[^ ]*vmlinuz[^ ]* .*' "$D/boot/grub/grub.cfg" | cut -c1-200)"
	dato "zona horaria del destino: $(readlink "$D/etc/localtime" 2>/dev/null || echo 'sin /etc/localtime')"
	dato "Calamares.log copiado al destino: $(ls "$D"/var/log/Calamares* 2>/dev/null | tr '\n' ' ')"
	dato "espacio usado en la raíz: $(df -h --output=used "$D" | tail -n 1 | tr -d ' ')"
	umount "$D/boot/efi"
	[ "$ESQUEMA" = luks ] && umount "$D/boot"
	umount "$D"
	[ "$ESQUEMA" = luks ] && timeout 60 cryptsetup close pulso-revision
else
	falla "no se pudo montar el destino para revisarlo"
fi

# --- Capturas de Calamares al registro ----------------------------------------
# Tres hojas: las pantallas que recorre la persona, la ventana entera a lo
# largo de la instalación y la parte de abajo (barra y texto) durante la
# --post-copia.
hoja() { # SALIDA CUÁNTAS PATRÓN RECORTE
	mapfile -t todas < <(ls "$S"/capturas/$3 2>/dev/null | sort)
	[ "${#todas[@]}" -gt 0 ] || return 1
	n=$2
	[ "${#todas[@]}" -lt "$n" ] && n=${#todas[@]}
	elegidas=()
	for i in $(seq 0 $((n - 1))); do
		elegidas+=("${todas[$((i * (${#todas[@]} - 1) / (n > 1 ? n - 1 : 1)))]}")
	done
	if [ "$4" = abajo ]; then
		for f in "${elegidas[@]}"; do
			magick "$f" -trim +repage -gravity south -crop 100%x22%+0+0 +repage "${f%.png}.abajo.png"
		done
		magick "${elegidas[@]/%.png/.abajo.png}" -append -resize '900x>' -quality 75 "$1"
	else
		magick montage "${elegidas[@]}" -trim -geometry 480x300+4+4 -tile 3x -quality 70 "$1"
	fi
}
hoja "$S/calamares-pantallas.jpg" 6 '*-pa.png' entera
hoja "$S/calamares-ventana.jpg" 9 '[0-9]*.png' entera
hoja "$S/calamares-barra.jpg" 14 '*-pc.png' abajo
for j in calamares-pantallas calamares-ventana calamares-barra; do
	[ -f "$S/$j.jpg" ] || continue
	echo "=== captura $j-$ESQUEMA.jpg ==="
	base64 -w 200 "$S/$j.jpg"
	echo "=== fin de la captura ==="
done

limpiar
trap - EXIT
# QEMU corre fuera del contenedor, como el usuario del runner.
chmod 666 "$S/disco.img"
terminar_prueba
