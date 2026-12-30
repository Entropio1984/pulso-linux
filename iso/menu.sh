#!/bin/sh
# Escribe el menú de arranque de la ISO: un solo grub.cfg para BIOS y UEFI,
# en los tres idiomas. También lo usa el "modo grub2" de Ventoy, que lo
# abre con su propio GRUB.
#
# Uso: menu.sh TAMANO_DE_LA_IMAGEN > grub.cfg     (en MiB)
set -eu
TAMANO=$1
AQUI=$(cd "$(dirname "$0")" && pwd)

# "initrd /boot/initrd" va completo, sin variables: Ventoy lee este archivo
# para saber cuál es.
entrada() { # TITULO ID [OPCION_DEL_KERNEL]
	cat <<-FIN
	menuentry "$1" --id $2 {
		echo "$(_ 'Cargando Pulso Linux...')"
		set enable_progress_indicator=1
		linux /boot/vmlinuz root=live:\$pulso_raiz rd.overlay=1 quiet splash loglevel=3 pulso.idioma=$IDIOMA${3:+ $3} \$pulso_extra
		initrd /boot/initrd
	}
	FIN
}

del_sistema() {
	entrada "Pulso Linux" "normal-$IDIOMA"
	entrada "$(_ 'Pulso Linux, modo gráfico seguro')" "seguro-$IDIOMA" \
		pulso.video=seguro
	entrada "$(_ 'Pulso Linux, copiado a la memoria')" "memoria-$IDIOMA" \
		"pulso.copiar=$TAMANO"
}

otras() {
	cat <<-FIN
	submenu "$(_ 'Otras opciones')" --id otras-$IDIOMA {
		menuentry "$(_ 'Comprobar la memoria USB')" --id comprobar {
			echo "$(_ 'Leyendo todo lo grabado. Puede tardar varios minutos.')"
			set enable_progress_indicator=1
			if sha256sum --check /boot/sha256.txt; then
				echo "$(_ 'Está bien grabada.')"
			else
				echo "$(_ 'Está mal grabada: graba la ISO otra vez, mejor en otra memoria.')"
			fi
			set enable_progress_indicator=0
			echo "$(_ 'Pulsa Enter para volver al menú.')"
			read pulso_tecla
		}
		menuentry "$(_ 'Probar la memoria RAM (Memtest86+)')" --id memtest {
			linux /boot/memtest.\$pulso_memtest
		}
		if [ "\$grub_platform" = efi ]; then
			menuentry "$(_ 'Configuración del equipo (UEFI)')" --id firmware { fwsetup }
		fi
		menuentry "$(_ 'Reiniciar')" --id reiniciar { reboot }
		menuentry "$(_ 'Apagar')" --id apagar { halt }
	}
	FIN
}

# Lo que sigue, en un idioma: LC_ALL elige la traducción.
en_idioma() { # LOCALE IDIOMA FUNCION ...
	(
		export LC_ALL="$1"
		IDIOMA=$2
		# shellcheck disable=SC2034 # las usa texto.sh
		TEXTOS=. PULSO_IDIOMAS=$AQUI/idiomas
		# shellcheck source=../srcpkgs/pulso-base/files/texto.sh
		. "$AQUI/../srcpkgs/pulso-base/files/texto.sh"
		shift 2
		for f in "$@"; do $f; done
	)
}

cat <<'FIN'
# Menú de arranque de Pulso Linux. Lo escribe iso/menu.sh.

# La memoria USB o el DVD de donde salió este archivo, por su identificador:
# así sirve aunque haya otra igual conectada, y aunque el programa que la
# grabó le haya cambiado el nombre.
set pulso_raiz=CDLABEL=PULSO_LIVE
if probe --set=pulso_id --fs-uuid $root; then
	set pulso_raiz=UUID=$pulso_id
fi

# Desde otro menú de GRUB, con la ISO guardada en un disco (loopback.cfg).
set pulso_extra=
if [ -n "$iso_path" ]; then
	set pulso_extra="iso-scan/filename=$iso_path"
fi

# gfxpayload es la pantalla que recibe el kernel. En una UEFI es la de este
# menú, que es la propia del monitor: en el modo gráfico seguro Xorg no puede
# cambiarla. En una BIOS es la de texto, y Xorg elige la mejor que tenga la
# tarjeta.
if [ "$grub_platform" = efi ]; then
	insmod efi_gop
	insmod efi_uga
	set gfxmode=auto
	set gfxpayload=keep
	set pulso_memtest=efi
else
	insmod vbe
	insmod vga
	set gfxmode=1024x768x32,1024x768,800x600x32,800x600,auto
	set gfxpayload=text
	set pulso_memtest=bin
fi

# Cuánto falta se muestra solo al cargar Linux (en un puerto USB viejo
# tarda). Antes taparía el menú, que también se carga de archivos.
set enable_progress_indicator=0
insmod progress

set color_normal=light-gray/black
set color_highlight=white/blue
set pulso_tema=/boot/grub/themes/pulso
if loadfont $pulso_tema/menu.pf2 $pulso_tema/consola.pf2; then
	insmod gfxterm
	insmod gfxterm_background
	insmod gfxmenu
	insmod jpeg
	insmod png
	terminal_output gfxterm
	background_color "#040814"
	set theme=$pulso_tema/theme.txt
fi

# Un submenú solo ve las variables exportadas.
export gfxmode gfxpayload theme pulso_raiz pulso_extra pulso_memtest

set default=0
set timeout=15
set timeout_style=menu

FIN
en_idioma es_ES.UTF-8 es del_sistema
printf 'submenu "English" --id en {\n'
en_idioma en_US.UTF-8 en del_sistema otras
printf '}\nsubmenu "Português" --id pt {\n'
en_idioma pt_BR.UTF-8 pt del_sistema otras
printf '}\n'
en_idioma es_ES.UTF-8 es otras
