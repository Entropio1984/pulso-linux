#!/bin/sh
# Lo que miran F1-4, F1-5 y un adelanto de F1-8 desde adentro del sistema.
# Corre como servicio de runit en el disco que arma imagen.sh. Cómo habla con
# f1-4-qemu.py está en ../comun.sh.
#
# pulso.prueba=CASO, en la línea del kernel, dice qué mirar:
#
#   normal            todo
#   seguro            el modo gráfico seguro, pedido en el menú
#   sin-controlador   ningún controlador maneja la gráfica
#   grafica-lenta     aparece 5 segundos después de que arrancan los servicios
#   sin-escritorio    Xorg no arranca nunca
#   clave             otro disco cifrado, que pide su clave en la etapa 1
#   emergencia        un disco que no se puede revisar
export S=/dev/ttyS1 PERSONA=julia
A=/usr/libexec/pulso-prueba
AJUSTES=/etc/xdg/pulso/xfce4/xfconf/xfce-perchannel-xml
CASO=$(tr ' ' '\n' < /proc/cmdline | sed -n 's/^pulso.prueba=//p')
# shellcheck source=../comun.sh
. "$A/comun.sh"
julia() { en_sesion "$@"; }

pantalla_de_inicio() {
	if ! esperar 120 pgrep -f lightdm-gtk-greeter; then
		falla "la pantalla de inicio no apareció: $(tail -n 5 /var/log/lightdm/lightdm.log | seguido)"
		capturar sin-pantalla-de-inicio
		return 1
	fi
	sleep 5
}
entrar() {
	pantalla_de_inicio || return 1
	for intento in 1 2 3; do
		decir "ESCRIBIR clave"
		! esperar 40 pgrep -x -u julia xfdesktop || break
	done
	if ! esperar 5 pgrep -x -u julia xfdesktop || ! esperar 30 pgrep -x -u julia xfce4-panel; then
		falla "la sesión de XFCE no abrió: $(tail -n 8 /home/julia/.xsession-errors | seguido)"
		capturar sin-sesion
		return 1
	fi
	[ "$intento" = 1 ] || dato "la clave se escribió $intento veces"
	sleep 8
}

# --- la consola 1 -----------------------------------------------------------------
# Lo que está escrito en ella (o en la copia ARCHIVO), un renglón por
# renglón. En vcsu1 cada letra va en Unicode, sin importar en qué lugar la
# tenga la tipografía de la consola.
consola() { # [ARCHIVO]
	python3 -c 'import sys
ancho = int(sys.argv[1])
letras = open(sys.argv[2], "rb").read().decode("utf-32-le", "replace")
for i in range(0, len(letras), ancho):
    print(letras[i:i + ancho].rstrip())' "$(stty size < /dev/tty1 | cut -d ' ' -f 2)" "${1:-/dev/vcsu1}"
}
en_consola() { consola ${2:+"$2"} | grep -q "$1"; }
avisa_que_arranca() {
	en_consola '^Pulso Linux está arrancando' /run/consola-de-antes ||
		{ consola /run/consola-de-antes | grep .; return 1; }
}
# Es la que se ve, y no la tapa una imagen (KDGETMODE da 0 si es de texto).
a_la_vista() {
	[ "$(fgconsole)" = 1 ] || { echo "se ve la consola $(fgconsole)"; return 1; }
	python3 -c 'import array, fcntl, sys
modo = array.array("i", [1])
with open("/dev/tty1") as consola:
    fcntl.ioctl(consola, 0x4B3B, modo)
sys.exit("la consola 1 está en modo gráfico" if modo[0] else 0)'
}

# Lo que pide algo en texto durante la etapa 1, con la animación delante.
# Lo arranca etapa1.sh: a esa altura no hay servicios.
etapa1() {
	case $CASO in
		clave) que="la pregunta por la clave de otro disco" texto="Enter passphrase" ;;
		emergencia) que="la consola de emergencia" texto="starting emergency shell" ;;
	esac
	if ! esperar 90 en_consola "$texto"; then
		falla "$que no apareció: $(consola | grep . | tail -n 5 | seguido)"
		capturar "sin-$CASO"
		return
	fi
	sleep 2
	si "$que está a la vista" a_la_vista
	capturar "$CASO"
	if [ "$CASO" = clave ]; then
		decir "ESCRIBIR otra"
		si "la clave escrita abre el disco" esperar 30 test -e /dev/mapper/datos
	else
		si "con una explicación en español" en_consola '^El arranque se detuvo'
		decir "ESCRIBIR uptime"
		si "en ella se ve lo que se teclea" esperar 5 en_consola 'uptime$'
		si "y obedece" esperar 5 en_consola 'load average'
		capturar "$CASO-obedece"
		decir "ESCRIBIR exit"
	fi
}

# --- el sistema -----------------------------------------------------------------
memoria() {
	ram=$(awk '/^MemTotal:/ { print $2 }' /proc/meminfo)
	es "algoritmo de la zram" "$(sed -n 's/.*\[\(.*\)\].*/\1/p' /sys/block/zram0/comp_algorithm)" zstd
	es "tamaño de la zram, en % de la RAM" "$(awk -v r="$ram" '/zram0/ { printf "%d", $3 * 100 / r + 0.5 }' /proc/swaps)" 50
	es "prioridad de la zram" "$(awk '/zram0/ { print $5 }' /proc/swaps)" 100
	es "vm.swappiness" "$(cat /proc/sys/vm/swappiness)" 100
	es "vm.page-cluster" "$(cat /proc/sys/vm/page-cluster)" 0
	es "vm.vfs_cache_pressure" "$(cat /proc/sys/vm/vfs_cache_pressure)" 50
	es "vm.dirty_bytes, en MiB" "$(($(cat /proc/sys/vm/dirty_bytes) / 1048576))" "$((ram / 1024 / 32))"
	es "memoria reciente que no se toca, en ms" "$(cat /sys/kernel/mm/lru_gen/min_ttl_ms)" 1000
	si "earlyoom corre con sus límites" pgrep -f 'earlyoom -r 0 -m 5 -s 10'
}
# El kernel les pone sda y sdb en el orden en que responden: se los reconoce
# por si giran (1) o no (0).
planificador() {
	for d in /sys/block/sd*/queue; do
		[ "$(cat "$d/rotational")" != "$1" ] || sed -n 's/.*\[\(.*\)\].*/\1/p' "$d/scheduler"
	done
}
registros() {
	logger -t pulso-prueba renglon-de-un-programa
	echo "pulso-prueba: renglon-del-kernel" > /dev/kmsg
	sleep 2
	[ -n "$(registro renglon-de-un-programa)" ] || { echo "falta el del programa"; return 1; }
	[ -n "$(registro renglon-del-kernel)" ] || { echo "falta el del kernel"; return 1; }
}
tarea_atrasada() {
	# /run/pulso/video es de este arranque.
	esperar 90 test /var/lib/pulso/tareas/trim -nt /run/pulso/video || { ls -l /var/lib/pulso/tareas; return 1; }
	[ ! /var/lib/pulso/tareas/limpieza -nt /run/pulso/video ] || { echo "corrió la limpieza, que no tocaba"; return 1; }
	sleep 1
	[ -n "$(registro 'pulso-trim.*/: .*trimmed')" ] || { registro pulso-trim; return 1; }
}
sistema() {
	si "corren los $(wc -l < /tmp/servicios) servicios de la lista, sin caerse" servicios
	es "idioma de la pantalla de inicio" \
		"$(tr '\0' '\n' < "/proc/$(pgrep -o -f lightdm-gtk-greeter)/environ" | sed -n 's/^LANG=//p')" es_ES.UTF-8
	si "el sistema se llama Pulso Linux" grep -q '^PRETTY_NAME="Pulso Linux"' /etc/os-release
	memoria
	si "/tmp quedó vacía al arrancar" test ! -e /tmp/de-antes
	es "planificador del SSD" "$(planificador 0)" mq-deadline
	es "planificador del disco mecánico" "$(planificador 1)" bfq
	si "hay registros de los programas y del kernel" registros
	si "chronyd tiene de dónde sacar la hora" esperar 30 sh -c 'chronyc -n sources | grep -q "^\^"'
	dato "$(date '+%Y-%m-%d %H:%M %Z'), $(chronyc tracking 2>&1 | sed -n 's/^Leap status *: /chrony dice: /p')"
	si "una tarea atrasada corre al encender, y la que no tocaba no" tarea_atrasada
	dato "$(registro 'pulso-trim.*trimmed')"
}

# --- XFCE -----------------------------------------------------------------------
tecla_windows() {
	decir "TECLAS meta_l"
	sleep 3
	capturar menu
	julia xdotool search --onlyvisible --name whisker || { echo "no se abrió el menú"; return 1; }
	decir "TECLAS esc"
	sleep 1
	# Super con una flecha acomoda la ventana y no abre el menú.
	julia xfce4-terminal &
	esperar 20 pgrep -x -u julia xfce4-terminal
	sleep 4
	decir "TECLAS meta_l-left"
	sleep 3
	capturar ventana-a-la-izquierda
	! julia xdotool search --onlyvisible --name whisker || { echo "también se abrió el menú"; return 1; }
	eval "$(julia xdotool getdisplaygeometry --shell)"
	ancho=$WIDTH
	eval "$(julia xdotool getactivewindow getwindowgeometry --shell)"
	pkill -x -u julia xfce4-terminal
	[ "$X" -lt 20 ] && [ $((WIDTH - ancho / 2)) -lt 20 ] && [ $((ancho / 2 - WIDTH)) -lt 20 ] ||
		{ echo "la ventana quedó en $X con $WIDTH de ancho, en una pantalla de $ancho"; return 1; }
}
cuenta_nueva() {
	# shellcheck disable=SC2016 # lo resuelve la sesión
	{
		es "XDG_CONFIG_DIRS en la sesión" "$(julia sh -c 'echo $XDG_CONFIG_DIRS')" /etc/xdg/pulso:/etc/xdg
		es "idioma de la sesión" "$(julia sh -c 'echo $LANG')" es_ES.UTF-8
	}
	si "una cuenta nueva sale con los ajustes de Pulso" julia "$A/ajustes.py" "$AJUSTES"
	es "carpetas en español" "$(julia xdg-user-dir DOWNLOAD)" /home/julia/Descargas
	es "con qué se abre una carpeta" "$(julia gio mime inode/directory | sed -n '1s/.* //p')" thunar.desktop
	si "están los permisos, la red, la tecla Windows, la energía y los ajustes" abiertos
	si "hay una sola copia de elogind y una de polkitd" una_copia
	si "hay sonido: una salida y el servidor de PulseAudio" sonido
	si "la tecla Windows abre el menú, y con una flecha acomoda la ventana" tecla_windows
	es "se puede suspender" "$(puede_suspender)" yes
}
nada_abierto() {
	esperar 40 sh -c '! pgrep -u julia' || { pgrep -a -u julia; return 1; }
}
mejora() {
	# La persona cambia dos cosas...
	julia xfconf-query -c xfce4-panel -p /panels/panel-1/size -s 48
	julia xfconf-query -c xfwm4 -p /general/theme -s Default-hdpi
	sleep 2
	# ...y una versión nueva de Pulso trae otras dos.
	sed -i '/name="icon-size"/s/value="[0-9]*"/value="20"/' "$AJUSTES/xfce4-panel.xml"
	sed -i '/name="FontName"/s/value="[^"]*"/value="Inter 11"/' "$AJUSTES/xsettings.xml"
	julia xfce4-session-logout --logout --fast
	esperar 40 sh -c '! pgrep -x -u julia xfce4-session' || { falla "la sesión no cerró"; return 1; }
	si "al cerrar la sesión no queda abierto ningún programa de la persona" nada_abierto
	entrar || return 1
	si "sigue habiendo sonido al volver a entrar" sonido
	es "la mejora se ve en la cuenta que ya existía" "$(julia xfconf-query -c xsettings -p /Gtk/FontName)" "Inter 11"
	si "todos los ajustes son los de la versión nueva, menos los que cambió la persona" \
		julia "$A/ajustes.py" "$AJUSTES" xfce4-panel/panels/panel-1/size=48 xfwm4/general/theme=Default-hdpi
	capturar despues-de-la-mejora
}
sin_memoria() {
	# Como la de un navegador, esta memoria se comprime a un tercio.
	julia timeout 120 python3 -c 'import os
x = []
while True:
    x.append((os.urandom(1365) + bytes(2731)) * 4096)'
	[ $? -ne 124 ] || { echo "a los 120 s seguía abierto"; return 1; }
	sleep 3
	for p in Xorg xfce4-session xfwm4 xfce4-panel; do
		pgrep -x "$p" > /dev/null || { echo "también se cerró $p"; return 1; }
	done
	[ -n "$(registro 'earlyoom.*SIG(TERM|KILL).*python3')" ] || { echo "no lo cerró earlyoom: $(registro 'Killed process')"; return 1; }
	servicios
}

# --- una gráfica que tarda -----------------------------------------------------------
grafica_lenta() {
	# shellcheck disable=SC1091 # se escribe en cada arranque
	es "modo de video" "$(. /run/pulso/video; echo "$MODO")" normal
	es "quién dibuja" "$(sed -n 's/.*(II) \(modeset\|VESA\|FBDEV\)(0): .*/\1/p' /var/log/Xorg.0.log | sort -u | seguido)" "modeset "
	echo lightdm > /tmp/servicios
	si "la pantalla de inicio esperó a la gráfica sin caerse" servicios
	si "y abrió Xorg una sola vez" test ! -e /var/log/Xorg.0.log.old
	dato "la gráfica apareció a los $(dmesg | sed -n 's/^\[ *\([0-9]*\).*Initialized bochs.*/\1/p') s de arrancar el kernel, y Xorg abrió a los $(
		awk '{ printf "%d", $22 / 100 }' "/proc/$(pgrep -o -x Xorg)/stat") s"
}

# --- sin escritorio ---------------------------------------------------------------
sin_escritorio() {
	if ! esperar 150 en_consola '^El escritorio no pudo arrancar'; then
		falla "el aviso no apareció: $(sv status pulso-desktop-check lightdm 2>&1 | seguido)$(consola | grep . | tail -n 5 | seguido)"
		capturar sin-aviso
		return
	fi
	pasa "aviso en la consola 1, a los $(encendido) s de arrancar el kernel"
	sleep 2
	si "el aviso está a la vista" a_la_vista
	si "dice qué hacer" en_consola 'elige el modo gráfico seguro'
	es "la pantalla de inicio deja de intentarlo" "$(sv status lightdm | cut -d : -f 1)" down
	capturar aviso
	decir "ESCRIBIR julia"
	sleep 2
	decir "ESCRIBIR clave"
	si "se puede entrar debajo del aviso, sin escritorio" esperar 20 pgrep -x -u julia bash
	capturar sin-escritorio
}

# ----------------------------------------------------------------------------------
if [ "${1:-}" = etapa1 ]; then
	etapa1
	exit
fi
cat /usr/share/pulso/servicios/* > /tmp/servicios
decir "INICIO $CASO, $(uname -r)"
if [ "$CASO" = sin-escritorio ]; then
	sin_escritorio
elif pantalla_de_inicio; then
	pasa "pantalla de inicio de sesión, a los $(encendido) s de arrancar el kernel"
	capturar inicio-de-sesion
	seguir=si
	case $CASO in
		normal) sistema ;;
		seguro) modo_seguro pedido ;;
		sin-controlador)
			si "sin dónde dibujar la animación, un aviso dice que está arrancando" avisa_que_arranca
			modo_seguro sin-respuesta ;;
		grafica-lenta) grafica_lenta; seguir= ;;
		*) seguir= ;; # alcanza con que el arranque llegue hasta aquí
	esac
	if [ -n "$seguir" ] && entrar; then
		pasa "entró a XFCE con la clave"
		dato "con el escritorio abierto se usan $(LC_ALL=C free -m | awk '/^Mem:/ { print $3 " MiB de " $2 }')"
		capturar escritorio
		si "la pantalla tiene al menos 1024x768" pantalla_grande
		dato "pantalla: $(pantalla_grande)"
		if [ "$CASO" = normal ]; then
			cuenta_nueva
			mejora
			antes=$(encendido)
			si "sin memoria, earlyoom cierra el programa que la ocupa y el escritorio sigue" sin_memoria
			dato "eso tardó $(($(encendido) - antes)) s; $(registro 'earlyoom.*SIG(TERM|KILL)')"
		fi
	fi
fi
[ ! -s /home/julia/.xsession-errors ] || { echo "--- .xsession-errors"; tail -n 40 /home/julia/.xsession-errors; }
decir FIN
sync
poweroff
sleep 60
