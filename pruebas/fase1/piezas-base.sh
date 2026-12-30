#!/bin/bash
# Las piezas de pulso-base que deciden algo, con equipos simulados: qué modo
# de video elige cada gráfica, los ajustes de memoria según la RAM y las
# tareas periódicas. No instala nada ni necesita ser root; el sistema en
# marcha lo miran F1-4 y F1-8.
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
espera() { # CASO MODO XORG (- si elige Xorg)
	local salida modo xorg
	salida=$(PATH=$T/bin:$PATH PULSO_SYS=$EQUIPO/sys PULSO_CMDLINE=$EQUIPO/cmdline \
		PULSO_RUN=$EQUIPO/run PULSO_DATOS=$BASE/video PULSO_MODULOS=$EQUIPO/modulos \
		sh "$BASE/libexec/video")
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

# El archivo que frena a los controladores frena a los mismos de las dos
# formas.
if diff <(sed -n 's/^blacklist //p' "$BASE/video/sin-controladores.conf") \
	<(sed -n 's|^install \(.*\) /bin/false$|\1|p' "$BASE/video/sin-controladores.conf"); then
	pasa "sin-controladores.conf nombra a los mismos para udev y para modprobe"
else
	falla "sin-controladores.conf no nombra a los mismos en blacklist y en install"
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
