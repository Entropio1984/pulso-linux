#!/bin/bash
# Las piezas de pulso-base que deciden algo, con equipos simulados: qué modo
# de video elige cada gráfica, qué pasa si el escritorio no llega, los
# ajustes de memoria según la RAM y las tareas periódicas. También, que los
# textos estén en los tres idiomas. No instala nada ni necesita ser root; el
# sistema en marcha lo miran F1-4 y F1-8.
#
# Requiere: bash y snooze
# Uso: bash pruebas/fase1/piezas-base.sh
set -uo pipefail

# shellcheck source=../fase0/comun.sh
. "$(cd "$(dirname "$0")" && pwd)/../fase0/comun.sh"
iniciar_prueba piezas-base

BASE=$RAIZ/srcpkgs/pulso-base/files
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

# --- modo de video -------------------------------------------------------------
# Programas falsos: contestan lo que diga el equipo simulado.
mkdir "$T/bin"
cat > "$T/bin/lspci" <<'FIN'
#!/bin/sh
# lspci -mm -s RANURA
echo "$3 \"VGA compatible controller\" \"Fabricante\" \"$(cat "$EQUIPO/chip/$3")\" \"\" \"\""
FIN
cat > "$T/bin/modprobe" <<'FIN'
#!/bin/sh
# modprobe -R ALIAS
cat "$EQUIPO/alias/$2" 2>/dev/null
FIN
cat > "$T/bin/modinfo" <<'FIN'
#!/bin/sh
# modinfo -F filename MÓDULO
case $3 in
	*fb) echo "/usr/lib/modules/k/kernel/drivers/video/fbdev/$3.ko.zst" ;;
	*) echo "/usr/lib/modules/k/kernel/drivers/gpu/drm/$3/$3.ko.zst" ;;
esac
FIN
chmod 755 "$T"/bin/*

nuevo_equipo() { # LÍNEA DEL KERNEL
	export EQUIPO=$T/equipo
	rm -rf "$EQUIPO"
	mkdir -p "$EQUIPO"/{chip,alias,modulos,run,sys/class/graphics,sys/bus/pci/devices}
	echo "$1" > "$EQUIPO/cmdline"
}
grafica() { # RANURA CLASE FABRICANTE PRINCIPAL CHIP [MÓDULO ...]
	local d=$EQUIPO/sys/bus/pci/devices/$1
	mkdir "$d"
	echo "$2" > "$d/class"
	echo "$3" > "$d/vendor"
	[ "$4" = - ] || echo "$4" > "$d/boot_vga"
	echo "pci:$1" > "$d/modalias"
	echo "$5" > "$EQUIPO/chip/$1"
	shift 5
	printf '%s\n' "$@" > "$EQUIPO/alias/pci:${d##*/}"
}
framebuffer() { mkdir "$EQUIPO/sys/class/graphics/fb0"; }

# Compara el modo y el controlador de Xorg que quedaron elegidos.
espera() { # CASO MODO XORG (- si elige Xorg) [MODO MOTIVO]
	local salida modo xorg
	salida=$(PATH=$T/bin:$PATH PULSO_SYS=$EQUIPO/sys PULSO_CMDLINE=$EQUIPO/cmdline \
		PULSO_RUN=$EQUIPO/run PULSO_DATOS=$BASE/video PULSO_MODULOS=$EQUIPO/modulos \
		sh "$BASE/libexec/video" "${@:4}")
	modo=$(sed -n 's/^MODO=//p' "$EQUIPO/run/pulso/video")
	xorg=$(sed -n 's/.*Driver "\(.*\)"/\1/p' "$EQUIPO/run/pulso/xorg.conf")
	# LightDM, los controladores y la suspensión tienen que ir con el modo.
	local lightdm=normal frenados=normal suspension=normal
	grep -qx 'logind-check-graphical=false' "$EQUIPO/run/pulso/lightdm.conf" && lightdm=seguro
	grep -qsx 'install nouveau /bin/false' "$EQUIPO/run/modprobe.d/pulso-video.conf" && frenados=seguro
	grep -qsx 'AllowSuspend=no' "$EQUIPO/run/elogind/sleep.conf.d/pulso-video.conf" && suspension=seguro
	if [ "$modo ${xorg:--} $lightdm $frenados $suspension" = "$2 $3 $2 $2 $2" ]; then
		pasa "$1: $salida"
	else
		falla "$1: se esperaba $2 con Xorg $3, y quedó $salida con Xorg ${xorg:--}, LightDM $lightdm, los controladores en modo $frenados y la suspensión en modo $suspension"
	fi
}

nuevo_equipo "ro quiet"
grafica 0000:01:00.0 0x030000 0x10de 1 "GK107 [GeForce GT 740]" nouveau
espera "GT 740 en una BIOS" seguro vesa

nuevo_equipo "ro quiet"
grafica 0000:01:00.0 0x030000 0x10de 1 "GK107 [GeForce GT 740]" nouveau
framebuffer
espera "GT 740 en UEFI" seguro fbdev

nuevo_equipo "ro quiet pulso.video=normal"
grafica 0000:01:00.0 0x030000 0x10de 1 "GK107 [GeForce GT 740]" nouveau
espera "GT 740, con pulso.video=normal" normal -

nuevo_equipo "ro quiet"
grafica 0000:01:00.0 0x030000 0x10de 1 "GK107 [GeForce GT 740]" nouveau nvidia
mkdir -p "$EQUIPO/modulos/updates/dkms"
: > "$EQUIPO/modulos/updates/dkms/nvidia.ko.zst"
espera "GT 740 con el controlador de NVIDIA instalado" normal -

nuevo_equipo "ro quiet"
grafica 0000:00:02.0 0x030000 0x8086 1 "2nd Generation Core Processor Family Integrated Graphics Controller" i915
grafica 0000:01:00.0 0x030200 0x10de 0 "GF108M [GeForce GT 540M]" nouveau
espera "ASUS K53SV (Intel y NVIDIA aparte)" normal -

nuevo_equipo "ro quiet"
grafica 0000:00:02.0 0x030000 0x8086 1 "HD Graphics 4000" i915
grafica 0000:01:00.0 0x030200 0x10de - "GK107M [GeForce GT 650M]" nouveau
espera "Portátil con Intel y una Kepler aparte" normal -

nuevo_equipo "ro quiet"
grafica 0000:01:00.0 0x030000 0x10de 1 "GP107 [GeForce GTX 1050]" nouveau
espera "NVIDIA Pascal" normal -

nuevo_equipo "ro quiet"
grafica 0000:00:05.0 0x030000 0x10de 1 "C51 [GeForce 6150 LE]" nouveau
espera "NVIDIA de 2005" seguro vesa

nuevo_equipo "ro quiet"
grafica 0000:01:00.0 0x030000 0x1002 1 "Caicos [Radeon HD 6450]" radeon
espera "Radeon" normal -

nuevo_equipo "ro quiet"
grafica 0000:01:00.0 0x030000 0x1106 1 "CN896 [Chrome 9 HC]" viafb
espera "VIA, que ningún controlador DRM maneja" seguro vesa

nuevo_equipo "ro quiet"
grafica 0000:00:02.0 0x030000 0x8086 1 "Device b0a0"
framebuffer
espera "Intel más nueva que el kernel" seguro fbdev

nuevo_equipo "ro quiet"
grafica 0000:00:01.0 0x030000 0x1af4 1 "Virtio 1.0 GPU" virtio_pci
espera "Máquina virtual con virtio" normal -

nuevo_equipo "ro quiet"
espera "Sin gráfica PCI (Hyper-V)" normal -

nuevo_equipo "ro nomodeset"
grafica 0000:00:02.0 0x030000 0x8086 1 "HD Graphics 4000" i915
espera "nomodeset escrito a mano" seguro vesa

nuevo_equipo "ro pulso.video=normal pulso.video=seguro"
grafica 0000:00:02.0 0x030000 0x8086 1 "HD Graphics 4000" i915
framebuffer
espera "pulso.video=seguro al final de la línea" seguro fbdev

nuevo_equipo "ro quiet"
grafica 0000:00:02.0 0x030000 0x8086 1 "HD Graphics 4000" i915
espera "la misma Intel, si el escritorio no llegó" seguro vesa seguro sin-respuesta

# El archivo que frena a los controladores frena a los mismos de las dos
# formas.
if diff <(sed -n 's/^blacklist //p' "$BASE/video/sin-controladores.conf") \
	<(sed -n 's|^install \(.*\) /bin/false$|\1|p' "$BASE/video/sin-controladores.conf"); then
	pasa "sin-controladores.conf nombra a los mismos para udev y para modprobe"
else
	falla "sin-controladores.conf no nombra a los mismos en blacklist y en install"
fi

# --- si el escritorio no llega -----------------------------------------------------
# aviso-escritorio en un sistema falso, con tiempos cortos. En cada escena
# (una carpeta) dicen qué pasa estos archivos:
#   sesion    hay una sesión gráfica
#   cae       la pantalla de inicio se cae: cada vez que la miran es otro
#             proceso, y su sesión a veces está y a veces no
#   muere     se cae apenas abre: cada vez que la miran no hay proceso
#   arregla   anda en cuanto la reinician
#   tarde     aparece después del aviso
# y en "ordenes" queda lo que se hizo.
cat > "$T/bin/loginctl" <<'FIN'
#!/bin/sh
case $1 in
	list-sessions)
		# Entrar por la consola de texto también abre una sesión.
		echo "c1 1000 julia seat0 tty2"
		pid=$ESCENA/servicios/lightdm/supervise/pid
		n=$(cat "$pid")
		if [ -e "$ESCENA/sesion" ]; then
			echo "c2 990 lightdm seat0"
		elif [ -e "$ESCENA/cae" ]; then
			echo $((n + 1)) > "$pid"
			[ $((n % 2)) = 0 ] || echo "c2 990 lightdm seat0"
		elif [ -e "$ESCENA/muere" ]; then
			: > "$pid"
		fi ;;
	show-session) if [ "$2" = c2 ]; then echo x11; else echo tty; fi ;;
esac
FIN
cat > "$T/bin/sv" <<'FIN'
#!/bin/sh
echo "$1 ${2##*/}" >> "$ESCENA/ordenes"
[ "$1 ${2##*/}" != "restart lightdm" ] || [ ! -e "$ESCENA/arregla" ] || : > "$ESCENA/sesion"
FIN
# Es lo primero que se pregunta después de escribir el aviso.
cat > "$T/bin/fgconsole" <<'FIN'
#!/bin/sh
cp "$ESCENA/tty1" "$ESCENA/aviso"
[ ! -e "$ESCENA/tarde" ] || : > "$ESCENA/sesion"
cat "$ESCENA/consola"
FIN
cat > "$T/bin/chvt" <<'FIN'
#!/bin/sh
echo "chvt $1" >> "$ESCENA/ordenes"
FIN
# Un programa que se llama agetty, como el que espera en la consola 1.
# shellcheck disable=SC2016 # lo resuelve el programa
printf '#!/bin/sh\nwhile [ -e "$0" ]; do sleep 1; done\n' > "$T/bin/agetty"
chmod 755 "$T"/bin/*
mkdir "$T/idiomas"
ln -s "$BASE/idiomas" "$T/idiomas/pulso-base"

nuevo_equipo "ro quiet"
grafica 0000:00:02.0 0x030000 0x8086 1 "HD Graphics 4000" i915

"$T/bin/agetty" > /dev/null 2>&1 &
login=$!
escenas=()
escena() { # NOMBRE MODO IDIOMA CONSOLA PROCESO-DE-LA-CONSOLA-1 [ARCHIVO ...]
	local e=$T/escenas/$1
	mkdir -p "$e"/servicios/{lightdm,agetty-tty1}/supervise "$e"/{run/pulso,dri}
	echo "MODO=$2" > "$e/run/pulso/video"
	echo "LANG=$3" > "$e/locale.conf"
	echo "$4" > "$e/consola"
	echo "$5" > "$e/servicios/agetty-tty1/supervise/pid"
	echo 100 > "$e/servicios/lightdm/supervise/pid"
	touch "$e/dri/card0" "$e/ordenes" "$e/tty1" "$e/aviso"
	shift 5
	(cd "$e" && for f in "$@"; do case $f in -*) rm -r "${f#-}" ;; *) touch "$f" ;; esac; done)
	env -u LC_ALL -u LC_MESSAGES -u LANG ESCENA="$e" PATH="$T/bin:$PATH" PULSO_ESPERA=1 PULSO_PAUSA=0.1 \
		PULSO_SERVICIOS="$e/servicios" PULSO_RUN="$e/run" PULSO_DRI="$e/dri" PULSO_TTY1="$e/tty1" \
		PULSO_LOCALE="$e/locale.conf" PULSO_TEXTO="$BASE/texto.sh" PULSO_IDIOMAS="$T/idiomas" \
		PULSO_SYS="$EQUIPO/sys" PULSO_CMDLINE="$EQUIPO/cmdline" PULSO_DATOS="$BASE/video" \
		timeout 30 sh "$BASE/libexec/aviso-escritorio" > "$e/registro" 2>&1 || echo "código $?" >> "$e/ordenes" &
	escenas+=($!)
}
# Compara lo que se hizo y los dos primeros textos del aviso.
quedo() { # NOMBRE TEXTO ORDENES [TÍTULO PRIMER-RENGLÓN]
	local e=$T/escenas/$1 ordenes aviso
	ordenes=$(tr '\n' ',' < "$e/ordenes")
	# shellcheck disable=SC2001 # quita los códigos de la pantalla
	aviso=$(sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$e/aviso" | grep . | sed -n '1,2p' | tr '\n' '|')
	if [ "$ordenes" = "$3" ] && [ "$aviso" = "${4:+$4|$5|}" ]; then
		pasa "$2"
	else
		cat "$e/registro" "$e/aviso"
		falla "$2: hizo \"$ordenes\" y avisó \"$aviso\""
	fi
}
escena llega normal es_CO.UTF-8 7 "$login" sesion
escena ninguno normal es_CO.UTF-8 1 "$login" -servicios/lightdm
escena sin-controlador normal es_CO.UTF-8 7 "$login" -dri/card0 arregla
escena se-cae normal es_CO.UTF-8 7 "$login" cae
escena se-cae-seguro seguro pt_BR.UTF-8 2 "$login" cae
escena muere normal es_CO.UTF-8 7 "$login" muere
escena tarde normal en_US.UTF-8 7 "$login" tarde
escena adentro normal es_CO.UTF-8 1 $$ cae
wait "${escenas[@]}"
kill "$login"

quedo llega "si el escritorio llega, no se toca nada" ""
quedo ninguno "sin pantalla de inicio no hay aviso" ""
quedo sin-controlador "si ningún controlador se hizo cargo, pasa al modo seguro y arranca de nuevo la pantalla de inicio" \
	"restart lightdm,"
if grep -qx MODO=seguro "$T/escenas/sin-controlador/run/pulso/video"; then
	pasa "el modo seguro quedó anotado ($(sed -n 's/^MOTIVO=//p' "$T/escenas/sin-controlador/run/pulso/video"))"
else
	falla "no quedó en modo seguro: $(cat "$T/escenas/sin-controlador/run/pulso/video")"
fi
quedo se-cae "si se cae siempre, la detiene, avisa y muestra la consola 1" \
	"down lightdm,restart agetty-tty1,chvt 1," "El escritorio no pudo arrancar." \
	"Reinicia el equipo con Ctrl+Alt+Supr y elige el modo gráfico seguro en el"
quedo muere "si se cae apenas abre, también" \
	"down lightdm,restart agetty-tty1,chvt 1," "El escritorio no pudo arrancar." \
	"Reinicia el equipo con Ctrl+Alt+Supr y elige el modo gráfico seguro en el"
quedo se-cae-seguro "en modo seguro dice dónde mirar, en portugués, y no mueve a quien está en la consola 2" \
	"down lightdm,restart agetty-tty1," "A área de trabalho falhou ao iniciar." \
	"O modo gráfico seguro já está ligado. O que falhou ficou anotado em"
quedo tarde "si aparece después del aviso, lo borra" \
	"restart agetty-tty1,chvt 1,restart agetty-tty1," "The desktop is taking a while to appear." \
	"If nothing changes in a minute, restart the computer with Ctrl+Alt+Del"
if ! grep -q '[a-z]' < <(sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$T/escenas/tarde/tty1"); then
	pasa "y la consola 1 queda limpia"
else
	falla "el aviso sigue en la consola 1: $(cat "$T/escenas/tarde/tty1")"
fi
quedo adentro "a quien ya entró en la consola 1 no lo saca" \
	"down lightdm," "El escritorio no pudo arrancar." \
	"Reinicia el equipo con Ctrl+Alt+Supr y elige el modo gráfico seguro en el"

# --- textos ------------------------------------------------------------------------
# Todo lo que se escribe con _ '...' tiene que estar en inglés y en
# portugués. Estos textos salen en la consola: su letra es la de CP437 (ni
# "ã" ni "õ") y corta en la columna 80.
grep -rhs "\$(_ '" "$BASE" | grep -v '^[[:space:]]*#' | sed "s/.*\$(_ '\([^']*\)').*/\1/" | sort -u > "$T/textos"
texto_en() { # IDIOMA TEXTO
	env -u LC_ALL -u LC_MESSAGES LANG="$1.UTF-8" TEXTOS=pulso-base PULSO_IDIOMAS="$T/idiomas" \
		sh -c '. "$1"; _ "$2"' sh "$BASE/texto.sh" "$2"
}
for idioma in es en pt_BR; do
	malos=
	while IFS= read -r t; do
		dice=$(texto_en "$idioma" "$t")
		[ "$idioma" = es ] || [ "$dice" != "$(texto_en es "$t")" ] || malos+="sin traducir \"$dice\"; "
		if ! echo "$dice" | iconv -f UTF-8 -t CP437 > "$T/cp437" 2>&1; then
			malos+="letras que la consola no tiene en \"$dice\"; "
		elif [ -n "$(LC_ALL=C awk 'length > 79' "$T/cp437")" ]; then
			malos+="más de 79 letras en un renglón de \"$dice\"; "
		fi
	done < "$T/textos"
	if [ -s "$T/textos" ] && [ -z "$malos" ]; then
		pasa "los $(wc -l < "$T/textos") textos de pulso-base en $idioma, y caben en la consola"
	else
		falla "textos en $idioma: ${malos:-no se encontró ninguno}"
	fi
done
if [ "$(texto_en fr 'El escritorio no pudo arrancar.')" = "The desktop could not start." ]; then
	pasa "un idioma sin traducción sale en inglés"
else
	falla "en francés sale \"$(texto_en fr 'El escritorio no pudo arrancar.')\""
fi

# --- memoria ---------------------------------------------------------------------
memoria() { # MiB DE RAM -> "fondo tope reciente"
	local p=$T/mem
	rm -rf "$p"
	mkdir -p "$p/sys/kernel/mm/lru_gen" "$p/proc/sys/vm"
	echo 0 | tee "$p/sys/kernel/mm/lru_gen/min_ttl_ms" "$p/proc/sys/vm/dirty_bytes" > "$p/proc/sys/vm/dirty_background_bytes"
	echo "MemTotal: $(($1 * 1024)) kB" > "$p/proc/meminfo"
	PULSO_CONF=$BASE/memoria.conf PULSO_SYS=$p/sys PULSO_PROC=$p/proc sh "$BASE/libexec/memoria"
	echo "$(($(cat "$p/proc/sys/vm/dirty_background_bytes") / 1048576))" \
		"$(($(cat "$p/proc/sys/vm/dirty_bytes") / 1048576))" "$(cat "$p/sys/kernel/mm/lru_gen/min_ttl_ms")"
}
obtenido="$(memoria 1024) | $(memoria 2048) | $(memoria 8192) | $(memoria 65536)"
if [ "$obtenido" = "16 48 1000 | 21 64 1000 | 85 256 1000 | 170 512 1000" ]; then
	pasa "memoria según la RAM (1, 2, 8 y 64 GiB): $obtenido"
else
	falla "memoria según la RAM: $obtenido"
fi

# --- tareas ----------------------------------------------------------------------
export PULSO_TAREAS=$T/tareas PULSO_ESPERA=0
mkdir -p "$PULSO_TAREAS"
tarea() { timeout 3 sh "$BASE/libexec/tarea" prueba 7d sh -c "echo corrio; exit ${1:-0}" 2>&1; }

salida=$(tarea)
if [[ $salida == corrio ]] && [ -e "$PULSO_TAREAS/prueba" ]; then
	pasa "una tarea que nunca corrió corre enseguida y lo anota"
else
	falla "la primera vez: $salida"
fi
salida=$(tarea)
if [ -z "$salida" ]; then
	pasa "recién hecha, espera a la semana siguiente"
else
	falla "corrió de nuevo enseguida: $salida"
fi
touch -d '8 days ago' "$PULSO_TAREAS/prueba"
salida=$(tarea)
if [[ $salida == corrio ]]; then
	pasa "atrasada (equipo apagado), corre al encender"
else
	falla "atrasada: $salida"
fi
touch -d '8 days ago' "$PULSO_TAREAS/prueba"
salida=$(tarea 3)
if [[ $salida == *"terminó con el código 3"* ]] && [ -z "$(tarea)" ]; then
	pasa "si falla lo dice, y no se repite sin parar"
else
	falla "tarea con error: $salida"
fi

# --- XDG_CONFIG_DIRS -------------------------------------------------------------
xdg() { env -i ${1:+XDG_CONFIG_DIRS="$1"} sh -c ". '$BASE/xdg.sh'; . '$BASE/xdg.sh'; echo \$XDG_CONFIG_DIRS"; }
obtenido="$(xdg "") $(xdg /etc/xdg/xdg-otro:/etc/xdg)"
if [ "$obtenido" = "/etc/xdg/pulso:/etc/xdg /etc/xdg/pulso:/etc/xdg/xdg-otro:/etc/xdg" ]; then
	pasa "XDG_CONFIG_DIRS: Pulso va primero, sin perder lo que había ni repetirse"
else
	falla "XDG_CONFIG_DIRS: $obtenido"
fi

terminar_prueba
