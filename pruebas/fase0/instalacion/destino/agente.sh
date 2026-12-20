#!/bin/sh
# Agente de la prueba de arranque (solo en la CI de la fase 0). Corre como
# servicio de runit en el sistema instalado, escribe lo que ve en la
# consola serie (líneas "PULSO-PRUEBA ...", que lee qemu-instalado.py) y
# lleva el plan de arranques de cada firmware:
#
#  1. kernel principal (saved_entry). En UEFI, además, rehace el
#     initramfs de los dos kernels con los ganchos de Void, como en una
#     actualización. Deja la prueba única del kernel de respaldo
#     (grub-reboot) y reinicia.
#  2. kernel de respaldo, una sola vez: GRUB tiene que haber borrado
#     next_entry. Reinicia.
#  3. de nuevo el principal (vuelta atrás). Deja otra vez la prueba
#     única del respaldo y reinicia.
#  4. kernel de respaldo y apaga.
#
# Plymouth se cierra de una forma distinta según el arranque (notas
# 2.5): 1 y 2 al final de la etapa 1 de runit; 3 y 4 lo dejan para
# LightDM. Así se ven las dos formas con los dos kernels, y cada
# comparación cambia una sola cosa.
S=/dev/ttyS0
E=/var/lib/pulso-prueba
# shellcheck source=grub.sh
. /usr/libexec/pulso-prueba/grub.sh

fw=bios
[ -d /sys/firmware/efi ] && fw=uefi
mkdir -p "$E"
n=$(($(cat "$E/arranques-$fw" 2>/dev/null || echo 0) + 1))
echo "$n" > "$E/arranques-$fw"
sync

decir() { echo "PULSO-PRUEBA $*" > "$S"; }
dato() { decir "DATO [$fw $n] $*"; }
pasa() { decir "PASA [$fw $n] $*"; }
falla() { decir "NO-PASA [$fw $n] $*"; }
una_linea() { tr '\n' ' ' | tr -s ' '; }

decir "INICIO firmware=$fw arranque=$n uptime=$(cut -d' ' -f1 /proc/uptime)"
salida=$(cat "$E/plymouth-salida" 2>/dev/null || echo etapa1)
dato "cierre de Plymouth en este arranque: $salida"

# --- Pantalla de inicio de sesión (F0-16) --------------------------------------
t=0
while [ $t -lt 180 ] && ! pgrep -f lightdm-gtk-greeter >/dev/null; do
	sleep 1
	t=$((t + 1))
done
if pgrep -f lightdm-gtk-greeter >/dev/null; then
	pasa "LightDM mostró la pantalla de inicio a los $(cut -d' ' -f1 /proc/uptime) s del arranque"
else
	falla "la pantalla de inicio de LightDM no apareció en 180 s"
fi
sleep 4
if pgrep -x plymouthd >/dev/null; then
	falla "plymouthd sigue corriendo con LightDM arriba"
else
	pasa "Plymouth ya no corre"
fi
activa=$(cat /sys/class/tty/tty0/active 2>/dev/null)
xvt=$(ps -o args= -C Xorg 2>/dev/null | grep -oE '(^| )vt[0-9]+' | head -n 1 | tr -d ' ')
dato "consola activa: ${activa:-?}; Xorg en: ${xvt:-?}"
if [ -n "$xvt" ] && [ "tty${xvt#vt}" = "$activa" ]; then
	pasa "la consola activa es la de Xorg, donde está LightDM"
else
	falla "la consola activa (${activa:-?}) no es la de Xorg (${xvt:-?})"
fi
decir "CAPTURA inicio-$fw-$n"
sleep 6

# --- Datos del sistema instalado -----------------------------------------------
dato "kernel: $(uname -r)"
dato "cmdline: $(cat /proc/cmdline)"
dato "machine-id: $(cat /etc/machine-id 2>/dev/null)"
dato "raíz: $(findmnt -no SOURCE,FSTYPE / | una_linea)| /boot: $(findmnt -no SOURCE,FSTYPE /boot | una_linea)"
dato "grubenv: $(grub-editenv list 2>&1 | una_linea)"
dato "teclado: $(grep -h '^KEYMAP=' /etc/rc.conf /etc/vconsole.conf 2>/dev/null | una_linea)"
# Video: los mensajes del kernel (sin las tablas ACPI, que se llaman BOCHS
# en QEMU), las tarjetas y la configuración del kernel que decide qué
# pantalla hay antes de que cargue bochs.
dato "video: $(dmesg | grep -iE 'drm|fbcon|efifb|vesafb|simplefb|bochs|virtio.gpu' | grep -v 'ACPI' | head -n 8 | cut -c1-120 | una_linea)"
dato "tarjetas: $(ls /sys/class/drm 2>/dev/null | una_linea)| fb0: $(cat /sys/class/graphics/fb0/name 2>/dev/null)"
dato "config del kernel: $(grep -hE '^CONFIG_(DRM_SIMPLEDRM|SYSFB_SIMPLEFB|FB_EFI|FB_VESA|DRM_FBDEV_EMULATION|FRAMEBUFFER_CONSOLE_DEFERRED_TAKEOVER|DRM_BOCHS)=' "/boot/config-$(uname -r)" 2>/dev/null | una_linea)"
dato "servicios caídos: $(sv status /var/service/* 2>/dev/null | grep -v '^run:' | cut -d';' -f1 | una_linea)"
# elogind y polkitd: sin servicio de runit, los arranca D-Bus cuando
# alguien los pide (post-copia, 9b). Tiene que haber una sola copia de
# cada uno y elogind tiene que conocer el puesto (seat0) de LightDM.
copias_elogind=$(pgrep -c -x 'elogind(-daemon)?')
copias_polkitd=$(pgrep -c -x polkitd)
if [ "$copias_elogind" = 1 ] && loginctl list-seats 2>/dev/null | grep -q seat0; then
	pasa "elogind arrancado por D-Bus: una sola copia y seat0 a la vista ($(loginctl list-sessions --no-legend 2>/dev/null | wc -l) sesiones)"
else
	falla "elogind: $copias_elogind copias; puestos: $(loginctl list-seats --no-legend 2>&1 | una_linea)"
fi
if [ "$copias_polkitd" -le 1 ]; then
	pasa "polkitd: $copias_polkitd copia (D-Bus lo arranca cuando alguien pide un permiso)"
else
	falla "polkitd: $copias_polkitd copias"
fi
dato "dbus, elogind, polkitd y lightdm: $(sv status dbus elogind polkitd lightdm 2>/dev/null | cut -d';' -f1 | sed 's|/var/service/||' | una_linea)"
dato "procesos de elogind y polkitd: $(ps -eo pid=,ppid=,etimes=,args= | awk '$4 ~ /[e]logind|[p]olkitd/' | while read -r pid padre t prog _; do printf '%s %s (padre: %s, hace %s s); ' "$pid" "$prog" "$(ps -o comm= -p "$padre")" "$t"; done)"
dato "activación por D-Bus: $(grep -H '^Exec=' /usr/share/dbus-1/system-services/org.freedesktop.login1.service /usr/share/dbus-1/system-services/org.freedesktop.PolicyKit1.service 2>/dev/null | sed 's|.*/||' | una_linea)"
dato "elogind y polkit en el registro: $(grep -hiE 'elogind|polkit' /var/log/socklog/everything/current 2>/dev/null | tail -n 6 | cut -c1-160 | una_linea)"
dato "plymouth en el registro:$(grep -ih plymouth /var/log/socklog/everything/current 2>/dev/null | grep -v 'ommand line' | tail -n 4 | cut -c1-160 | una_linea)"

principal=$(kernel_version linux)
respaldo=$(kernel_version linux-lts)
e_principal=$(grub_entrada "$principal")
e_respaldo=$(grub_entrada "$respaldo")
dato "entradas: principal $e_principal; respaldo $e_respaldo"
kernel=$(uname -r)

case $n in
1)
	if [ "$kernel" = "$principal" ]; then
		pasa "arrancó el kernel principal ($principal), el de saved_entry"
	else
		falla "arrancó $kernel y saved_entry apunta al principal ($principal)"
	fi
	if [ "$fw" = uefi ]; then
		# Como una actualización del kernel: los ganchos de Void rehacen el
		# initramfs dentro del sistema instalado, con udev de verdad.
		t0=$(date +%s)
		if xbps-reconfigure -f "$(kernel_paquete linux)" "$(kernel_paquete linux-lts)" > /tmp/reconf.log 2>&1; then
			pasa "xbps-reconfigure rehízo el initramfs de los dos kernels en $(($(date +%s) - t0)) s"
		else
			falla "xbps-reconfigure de los kernels falló: $(tail -n 3 /tmp/reconf.log | una_linea)"
		fi
		for v in "$principal" "$respaldo"; do
			l=$(lsinitrd "/boot/initramfs-$v.img" 2>/dev/null)
			dato "initramfs rehecho $v: tema $(echo "$l" | grep -c 'plymouth/themes/pulso-prueba/') archivos; teclado $(echo "$l" | grep -oE 'keymaps/[^ ]+' | head -n 1); video $(echo "$l" | grep -oE '(bochs|virtio.gpu|simpledrm)[^ ]*\.ko[^ ]*' | sort -u | una_linea)"
		done
		e_despues=$(grub_entrada "$principal")
		if [ "$(grub-editenv list | sed -n 's/^saved_entry=//p')" = "$e_despues" ]; then
			pasa "después de 50-grub, saved_entry sigue apuntando a una entrada que existe"
		else
			falla "después de 50-grub, saved_entry no coincide con el menú nuevo"
		fi
	fi
	echo etapa1 > "$E/plymouth-salida"
	if grub-reboot "$e_respaldo"; then
		dato "grub-reboot $e_respaldo; grubenv: $(grub-editenv list | una_linea)"
	else
		falla "grub-reboot falló"
	fi
	decir "REINICIO"
	sync
	reboot
	;;
2)
	if [ "$kernel" = "$respaldo" ]; then
		pasa "grub-reboot: arrancó una vez el kernel de respaldo ($respaldo)"
	else
		falla "grub-reboot pidió el respaldo ($respaldo) y arrancó $kernel"
	fi
	siguiente=$(grub-editenv list | sed -n 's/^next_entry=//p')
	if [ -z "$siguiente" ]; then
		pasa "GRUB borró next_entry al arrancar: la prueba vale una sola vez"
	else
		falla "next_entry sigue puesto ($siguiente): GRUB no pudo escribir grubenv"
	fi
	echo lightdm > "$E/plymouth-salida"
	decir "REINICIO"
	sync
	reboot
	;;
3)
	if [ "$kernel" = "$principal" ]; then
		pasa "vuelta atrás: sin tocar nada, volvió al kernel principal ($principal)"
	else
		falla "después de la prueba única arrancó $kernel y no el principal ($principal)"
	fi
	echo lightdm > "$E/plymouth-salida"
	if grub-reboot "$e_respaldo"; then
		dato "grub-reboot $e_respaldo (otra vez, para el cierre de LightDM con el kernel de respaldo)"
	else
		falla "grub-reboot falló"
	fi
	decir "REINICIO"
	sync
	reboot
	;;
4)
	if [ "$kernel" = "$respaldo" ]; then
		pasa "grub-reboot: arrancó otra vez el kernel de respaldo ($respaldo)"
	else
		falla "grub-reboot pidió el respaldo ($respaldo) y arrancó $kernel"
	fi
	# El otro firmware empieza otra vez con el cierre de la etapa 1.
	echo etapa1 > "$E/plymouth-salida"
	decir "APAGADO"
	sync
	poweroff
	;;
*)
	decir "APAGADO"
	sync
	poweroff
	;;
esac
