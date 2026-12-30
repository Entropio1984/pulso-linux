# shellcheck shell=sh
# Lo que comparten los agentes de F1-4 (sistema/agente.sh), F1-7
# (iso/agente.sh) y F1-11 (instalado/agente.sh). Corren adentro del sistema y
# hablan con el lado de afuera (maquina.py) por un puerto serie, un renglón
# por vez:
#
#   PASA, NO-PASA o DATO texto    un resultado
#   CAPTURA nombre                que QEMU saque una foto de la pantalla
#   ESCRIBIR texto                que escriba eso y toque Enter
#   TECLAS a-b                    que toque esas teclas juntas
#   FIN                           no hay más; el equipo se apaga
#
# Quien lo incluye define S, el puerto serie, A, la carpeta con en-sesion.py,
# y PERSONA, de quién es la sesión de XFCE.
export SVDIR=/var/service

decir() { echo "$*" > "$S"; }
pasa() { decir "PASA $*"; }
falla() { decir "NO-PASA $*"; }
dato() { decir "DATO $*"; }
seguido() { tr '\n' ' ' | tr -s ' '; }
encendido() { cut -d. -f1 /proc/uptime; }
registro() { grep -rhs -E "$1" /var/log/socklog/ | tail -n 1; }

# si TEXTO ORDEN...: pasa si la orden termina bien; si no, cuenta qué dijo.
si() {
	texto=$1
	shift
	if salida=$("$@" 2>&1); then
		pasa "$texto"
	else
		falla "$texto: $(echo "$salida" | tail -n 12 | seguido)"
	fi
}
# es TEXTO VALOR ESPERADO
es() {
	if [ "$2" = "$3" ]; then
		pasa "$1: $2"
	else
		falla "$1: es \"$2\" y se esperaba \"$3\""
	fi
}
# esperar SEGUNDOS ORDEN...
esperar() {
	n=$1
	shift
	until "$@" > /dev/null 2>&1; do
		n=$((n - 1))
		[ "$n" -gt 0 ] || return 1
		sleep 1
	done
}
capturar() {
	decir "CAPTURA $1"
	sleep 2
}
en_sesion() { "$A/en-sesion.py" "$PERSONA" "$@"; }

# --- el sistema -----------------------------------------------------------------
# Todos corriendo desde que arrancó el equipo. Uno que se cae y vuelve a
# arrancar también dice "run", pero hace menos tiempo.
servicios() {
	bien=0
	desde=$(ps -o etimes= -p "$(pgrep -o -x runsvdir)")
	while read -r s; do
		estado=$(sv status "$s" 2>&1)
		corre=$(echo "$estado" | sed -n 's/^run: [^(]*(pid [0-9]*) \([0-9]*\)s.*/\1/p')
		# Los de tareas terminan y vuelven a empezar cada vez que les toca.
		case $s in pulso-trim|pulso-cleanup) corre=${corre:+$desde} ;; esac
		if [ $((desde - ${corre:--999})) -gt 20 ]; then
			echo "$estado (el equipo arrancó hace $desde s)"
			bien=1
		fi
	done < /tmp/servicios
	return "$bien"
}
# D-Bus los arranca cuando alguien los pide. Con un servicio de runit además,
# uno de los dos se quedaba reintentando para siempre (fase 0).
una_copia() {
	for p in elogind polkitd; do
		[ ! -e "/var/service/$p" ] || { echo "$p también es un servicio de runit"; return 1; }
		[ "$(pgrep -c -x "$p(-daemon)?")" = 1 ] || { echo "$p: $(pgrep -a "$p")"; return 1; }
	done
}
puede_suspender() {
	dbus-send --system --print-reply --dest=org.freedesktop.login1 /org/freedesktop/login1 \
		org.freedesktop.login1.Manager.CanSuspend 2>&1 | sed -n 's/.*string "\(.*\)"/\1/p'
}

# --- XFCE -----------------------------------------------------------------------
# Segundos desde que arrancó el kernel hasta que se abrió PROGRAMA.
abrio() { awk '{ printf "%d", $22 / 100 }' "/proc/$(pgrep -o -x -u "$PERSONA" "$1")/stat"; }
usada() { LC_ALL=C free -m | awk '/^Mem:/ { print $3 " MiB de " $2 }'; }
foto_del_escritorio() { # NOMBRE
	chvt 7
	sleep 2
	capturar "$1"
}
idioma() { # LOCALE TECLADO ZONA DESCARGAS
	# shellcheck disable=SC2016 # lo resuelve la sesión
	es "idioma del escritorio" "$(en_sesion sh -c 'echo $LANG')" "$1"
	es "teclado del escritorio" "$(en_sesion setxkbmap -query | sed -n 's/^layout: *//p')" "$2"
	es "zona horaria" "$(readlink -f /etc/localtime | sed 's|.*/zoneinfo/||')" "$3"
	es "carpeta de descargas" "$(en_sesion xdg-user-dir DOWNLOAD)" "/home/$PERSONA/$4"
}
abiertos() {
	for p in xfce-polkit nm-applet xcape xfce4-power-manager xfsettingsd; do
		esperar 20 pgrep -f -u "$PERSONA" "$p" || { echo "falta $p"; return 1; }
	done
}
sonido() {
	# shellcheck disable=SC2016 # lo resuelve la sesión
	esperar 30 en_sesion sh -c 'test -S "$XDG_RUNTIME_DIR/pulse/native"' || { echo "falta el servidor de PulseAudio"; return 1; }
	en_sesion wpctl status > /tmp/wpctl 2>&1
	sed -n '/Sinks:/,/Sources:/p' /tmp/wpctl | grep -q '\[vol' || { cat /tmp/wpctl; return 1; }
}
# ANCHOxALTO; termina mal si es menos de 1024x768.
pantalla_grande() {
	en_sesion python3 -c 'import ctypes
x = ctypes.CDLL("libX11.so.6")
x.XOpenDisplay.restype = ctypes.c_void_p
d = ctypes.c_void_p(x.XOpenDisplay(None))
ancho, alto = x.XDisplayWidth(d, 0), x.XDisplayHeight(d, 0)
print(f"{ancho}x{alto}")
raise SystemExit(ancho < 1024 or alto < 768)'
}

# --- modo gráfico seguro ----------------------------------------------------------
sin_controladores() {
	[ ! -e /dev/dri ] || { ls -l /dev/dri; return 1; }
	! grep -E '^(bochs|nouveau|i915|amdgpu|radeon|simpledrm) ' /proc/modules
}
modo_seguro() { # MOTIVO
	# shellcheck disable=SC1091 # se escribe en cada arranque
	es "modo de video" "$(. /run/pulso/video; echo "$MODO por $MOTIVO")" "seguro por $1"
	si "ningún controlador de video" sin_controladores
	es "quién dibuja" "$(sed -n 's/.*(II) \(VESA\|FBDEV\)(0): .*/\1/p' /var/log/Xorg.0.log | sort -u | seguido)" \
		"$([ -d /sys/firmware/efi ] && echo "FBDEV " || echo "VESA ")"
	case $(puede_suspender) in
		na|no) pasa "suspender está apagado: la pantalla no volvería" ;;
		*) falla "se ofrece suspender en modo seguro ($(puede_suspender))" ;;
	esac
}
