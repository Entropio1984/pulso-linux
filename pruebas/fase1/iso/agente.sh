#!/bin/sh
# Lo que mira F1-7 desde adentro del sistema en vivo. No va en la ISO, que se
# prueba tal como se publica: f1-7-qemu.py lo conecta en otro disco y lo abre
# desde la consola 2, con la cuenta y el teclado de la live, como podría
# hacerlo una persona. Cómo habla con él está en ../comun.sh; además:
#
#   SACAR    que desconecte la memoria USB
#
# Lo que tiene que encontrar viene en las variables: IDIOMA (es, en, pt),
# VIDEO (normal, seguro), COPIA (si, no, o nada si no se pidió) y MIRAR
# (todo, o nada si alcanza con lo que cambia en ese caso).
export S=/dev/ttyS0 PERSONA=pulso
# shellcheck source=../comun.sh
. "$A/comun.sh"
RAIZ_ISO=/run/rootfsbase

case $IDIOMA in
	es) locale=es_CO.UTF-8 teclado=latam zona=America/Bogota descargas=Descargas ;;
	en) locale=en_US.UTF-8 teclado=us zona=UTC descargas=Downloads ;;
	pt) locale=pt_BR.UTF-8 teclado=br zona=America/Sao_Paulo descargas=Downloads ;;
esac

# Segundos desde que arrancó el kernel hasta que se abrió PROGRAMA.
abrio() { awk '{ printf "%d", $22 / 100 }' "/proc/$(pgrep -o -x -u pulso "$1")/stat"; }
usada() { LC_ALL=C free -m | awk '/^Mem:/ { print $3 " MiB de " $2 }'; }
a_la_vista() { # vuelve al escritorio, y a mostrarlo
	chvt 7
	sleep 2
	capturar "$1"
}

idioma() {
	# shellcheck disable=SC2016 # lo resuelve la sesión
	es "idioma del escritorio" "$(en_sesion sh -c 'echo $LANG')" "$locale"
	es "teclado del escritorio" "$(en_sesion setxkbmap -query | sed -n 's/^layout: *//p')" "$teclado"
	es "zona horaria" "$(readlink -f /etc/localtime | sed 's|.*/zoneinfo/||')" "$zona"
	es "carpeta de descargas" "$(en_sesion xdg-user-dir DOWNLOAD)" "/home/pulso/$descargas"
}
servicios_live() {
	# Los discos son de otros sistemas: estos dos no van.
	cat /usr/share/pulso/servicios/* | grep -vx -e pulso-trim -e pulso-cleanup > /tmp/servicios
	si "corren los $(wc -l < /tmp/servicios) servicios de la lista, sin caerse" servicios
	si "ni las tareas de un equipo instalado" sh -c '! pgrep -a "pulso-(trim|cleanup)"'
}
memoria() {
	es "tamaño de la zram, en % de la RAM" "$(awk '/^MemTotal:/ { r = $2 } /zram0/ { printf "%d", $3 * 100 / r + 0.5 }' \
		/proc/meminfo /proc/swaps)" 100
	dato "con el escritorio abierto se usan $(usada)"
}
# Lo que va a copiar el instalador: la imagen como salió, sin la cuenta de la
# live ni sus permisos.
imagen_original() {
	[ "$(stat -f -c %T $RAIZ_ISO)" = squashfs ] || { echo "$RAIZ_ISO no es la SquashFS"; return 1; }
	! grep -h '^pulso:' $RAIZ_ISO/etc/passwd $RAIZ_ISO/etc/shadow || return 1
	grep -q '^root:[!*]' $RAIZ_ISO/etc/shadow || { echo "root tiene clave"; return 1; }
	for f in etc/sudoers.d/pulso-live etc/polkit-1/rules.d/10-pulso-live.rules \
		etc/lightdm/lightdm.conf.d/60-pulso-live.conf var/cache/xbps; do
		[ ! -e "$RAIZ_ISO/$f" ] || { echo "trae $f"; return 1; }
	done
	[ ! -s $RAIZ_ISO/etc/machine-id ] || { echo "trae un machine-id"; return 1; }
}
con_que_se_abre() {
	for t in text/html=firefox x-scheme-handler/https=firefox text/plain=mousepad image/png=ristretto \
		application/pdf=Evince video/mp4=mpv audio/mpeg=mpv application/zip=xarchiver inode/directory=thunar; do
		con=$(en_sesion gio mime "${t%=*}" | sed -n '1s/.* //p')
		case $con in *"${t#*=}".desktop) ;; *) echo "${t%=*} se abre con ${con:-nada}"; return 1 ;; esac
	done
}
navegador() {
	en_sesion firefox > /tmp/firefox 2>&1 &
	esperar 60 pgrep -u pulso -f 'firefox.*-contentproc.* tab$' ||
		{ tail -n 5 /tmp/firefox; pgrep -a -u pulso firefox | cut -c 1-200; return 1; }
	sleep 10
	dato "con Firefox abierto se usan $(usada)"
	capturar navegador
	pkill -u pulso -x 'firefox(-bin)?'
}
# Todo lo de la ISO, por si algo se quedó en la memoria USB.
leer_todo() { find $RAIZ_ISO -xdev -type f -exec cat {} + > /dev/null; }
suelta() {
	! grep -E ' /run/initramfs/(live|isoscan) ' /proc/mounts || return 1
	[ "$(losetup -n -O BACK-FILE | sort -u)" = /run/initramfs/squashed.img ] || { losetup -l; return 1; }
}
copia() {
	es "copia a la memoria" "$(cat /run/pulso/copia)" "$COPIA"
	if [ "$COPIA" = no ]; then
		si "sin memoria para copiar, sigue desde la memoria USB" grep -q ' /run/initramfs/live ' /proc/mounts
		return
	fi
	si "la memoria USB quedó suelta" suelta
	decir SACAR
	si "la memoria USB se sacó" esperar 20 test ! -e /dev/disk/by-label/PULSO_LIVE
	si "sin ella se puede leer todo el sistema" leer_todo
}

# ----------------------------------------------------------------------------------
decir "INICIO $(uname -r)"
if esperar 150 pgrep -x -u pulso xfce4-panel && esperar 30 pgrep -x -u pulso xfdesktop; then
	pasa "el escritorio abre solo, a los $(abrio xfce4-panel) s de arrancar el kernel"
	sleep 8
	a_la_vista escritorio
	idioma
	si "la pantalla tiene al menos 1024x768" pantalla_grande
	dato "pantalla: $(pantalla_grande)"
	memoria
	case $VIDEO in seguro) modo_seguro pedido ;; esac
	[ -z "$COPIA" ] || copia
	if [ "$MIRAR" = todo ]; then
		servicios_live
		si "la imagen que copia el instalador está limpia" imagen_original
		si "están los permisos, la red, la tecla Windows, la energía y los ajustes" abiertos
		si "hay una sola copia de elogind y una de polkitd" una_copia
		si "hay sonido: una salida y el servidor de PulseAudio" sonido
		case $(puede_suspender) in
			na|no) pasa "no se suspende a mitad de una instalación" ;;
			*) falla "se ofrece suspender ($(puede_suspender))" ;;
		esac
		si "cada archivo se abre con su programa" con_que_se_abre
		si "abre Firefox" navegador
		decir "TECLAS meta_l"
		sleep 3
		capturar menu
		decir "TECLAS esc"
	fi
	decir FIN
	# Como lo haría una persona, con el botón del menú.
	en_sesion xfce4-session-logout --halt --fast
else
	falla "XFCE no abrió: $(tail -n 8 /home/pulso/.xsession-errors /var/log/lightdm/lightdm.log 2>&1 | seguido)"
	a_la_vista sin-escritorio
	decir FIN
	poweroff
fi
