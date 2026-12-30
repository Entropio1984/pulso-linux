#!/bin/sh
# Lo que mira F1-11 desde adentro del equipo recién instalado. El instalador
# no lo conoce: f1-10-qemu.py lo conecta en otro disco y lo abre desde la
# consola 2, con la cuenta, la clave y el teclado que se eligieron en las
# pantallas, como podría hacerlo una persona. Cómo habla con él está en
# ../comun.sh.
#
# Lo que tiene que encontrar viene en las variables:
#   IDIOMA CUENTA      es, en o pt; la cuenta que se creó
#   CIFRADO WINDOWS    si o no
#   VIDEO KERNEL       normal o seguro; nuevo o viejo (el de respaldo)
#   MIRAR              todo, o nada si alcanza con que abra
#   VEZ                cuántas veces se encendió: va en el nombre de la foto
#   DESPUES            la entrada del menú para el próximo arranque, solo una
#                      vez (grub-reboot), o nada
#   HORA               la hora verdadera al encender, en segundos
#   CLAVE FRASE        las que se escribieron: no pueden quedar anotadas
#   PROGRAMAS          los de iso/ligera.txt
export S=/dev/ttyS0 PERSONA="$CUENTA"
# shellcheck source=../comun.sh
. "$A/comun.sh"

case $IDIOMA in
	es) locale=es_CO.UTF-8 teclado=latam consola=la-latin1 zona=America/Bogota descargas=Descargas ;;
	en) locale=en_US.UTF-8 teclado=us consola=us zona=America/New_York descargas=Downloads ;;
	pt) locale=pt_BR.UTF-8 teclado=br consola=br-abnt2 zona=America/Sao_Paulo descargas=Downloads ;;
esac
variable() { sed -n "s/^$1=//p" "$2" | tr -d '"'; }

# --- lo que se copió ----------------------------------------------------------------
sin_restos() {
	for p in pulso-live pulso-calamares kpmcore; do
		! xbps-query "$p" > /dev/null 2>&1 || { echo "sigue $p"; return 1; }
	done
	for f in /usr/bin/pulso-install /usr/bin/calamares /usr/lib/calamares /usr/share/calamares /usr/libexec/pulso-live \
		/usr/lib/dracut/modules.d/92pulso-live /etc/runit/core-services/00-pulso-live.sh /etc/sudoers.d/pulso-live \
		/etc/polkit-1/rules.d/10-pulso-live.rules /etc/lightdm/lightdm.conf.d/60-pulso-live.conf \
		/etc/xdg/pulso-live /home/pulso; do
		[ ! -e "$f" ] || { echo "queda $f"; return 1; }
	done
	! getent passwd pulso || return 1
	for i in /boot/initramfs-*.img; do
		! lsinitrd "$i" 2> /dev/null | grep -E 'dmsquash|pulso-live' || { echo "en $i"; return 1; }
	done
}
# Todos, y pedidos por su nombre: quitar uno no se lleva a los demás.
programas() {
	xbps-query -m | sed 's/-[^-]*$//' > /tmp/pedidos
	for p in $PROGRAMAS; do
		grep -qxF "$p" /tmp/pedidos || { echo "falta $p, o se iría con otro"; return 1; }
	done
	sobran=$(xbps-query -O)
	[ -z "$sobran" ] || { echo "nadie necesita $sobran"; return 1; }
}
archivos_enteros() { xbps-pkgdb -a; }

# --- quién es este equipo --------------------------------------------------------------
nombre() {
	grep -qxE '[0-9a-f]{32}' /etc/machine-id || { echo "machine-id: $(cat /etc/machine-id)"; return 1; }
	cmp /etc/machine-id /var/lib/dbus/machine-id || return 1
	[ "$(uname -n)" = "$(cat /etc/hostname)" ] || { echo "se llama $(uname -n)"; return 1; }
	grep -qE "^127\.0\.1\.1[[:space:]]+$(uname -n)\$" /etc/hosts || { cat /etc/hosts; return 1; }
}
cuenta() {
	es "grupos de la cuenta" "$(id -nG "$PERSONA" | tr ' ' '\n' | sort | seguido)" \
		"$(printf '%s\n' "$PERSONA" audio input lp network optical scanner storage users video wheel | sort | seguido)"
	si "root no tiene clave" grep -q '^root:!' /etc/shadow
	si "para administrar pide la clave" sh -c "! su $PERSONA -c 'sudo -n true' 2> /dev/null"
	si "nadie entra sin escribir su clave" sh -c '! grep -rhE "^[[:space:]]*autologin-user *= *[^ ]" /etc/lightdm'
}
reloj() {
	if [ "$WINDOWS" = si ]; then
		es "el reloj del equipo guarda la hora local, como Windows" "$(variable HARDWARECLOCK /etc/rc.conf)" localtime
		es "con su zona, para entenderla al arrancar" "$(variable TIMEZONE /etc/rc.conf)" "$zona"
	else
		es "el reloj del equipo guarda la hora universal" "$(variable HARDWARECLOCK /etc/rc.conf)" utc
	fi
	corrida=$(($(date +%s) - HORA))
	si "la hora es la verdadera ($(date '+%H:%M %Z'), $corrida s desde que se encendió)" \
		[ "$corrida" -ge 0 -a "$corrida" -lt 1800 ]
}

# --- los discos ---------------------------------------------------------------------------
discos() {
	raro=$(awk '!/^[[:space:]]*(#|$)/ {
		for (i = 1; i <= n; i++) if (index(antes[i], ($2 == "/" ? "" : $2) "/") == 1) print antes[i], "antes que", $2
		if ($2 ~ /^\// && $4 !~ /noatime/) print $2, "sin noatime"
		antes[++n] = $2
	}' /etc/fstab)
	[ -z "$raro" ] || { echo "$raro"; return 1; }
	! findmnt /tmp || { echo "/tmp gasta memoria"; return 1; }
	[ "$(findmnt -n -o FSTYPE /)" = ext4 ] || return 1
	for i in /sys/block/*/*/start; do
		[ $(($(cat "$i") % 2048)) -eq 0 ] || { echo "$i no empieza en un múltiplo de 1 MiB"; return 1; }
	done
}
cifrado() {
	capa=$(findmnt -n -o SOURCE /)
	cryptsetup status "${capa##*/}" > /tmp/capa
	disco=$(sed -n 's/^ *device: *//p' /tmp/capa)
	grep -q 'flags:.*discards' /tmp/capa || { echo "el TRIM no llega al disco"; return 1; }
	cryptsetup luksDump "$disco" > /tmp/luks || return 1
	[ "$(grep -cE '^Version:[[:space:]]*2$|PBKDF: *argon2id' /tmp/luks)" = 2 ] || { cat /tmp/luks; return 1; }
	memoria=$(sed -n 's/^[[:space:]]*Memory:[[:space:]]*//p' /tmp/luks | sort -n | tail -n 1)
	[ "$memoria" -le 524288 ] || { echo "para abrirlo hacen falta $memoria KiB"; return 1; }
	[ "$(findmnt -n -o FSTYPE /boot)" = ext4 ] || { echo "/boot no está aparte"; return 1; }
}
# Lo de Windows sigue ahí, y entero (windows.sh).
windows_entero() {
	mkdir -p /tmp/windows
	mount -t ntfs-3g -o ro "$(blkid -L Windows)" /tmp/windows || return 1
	(cd /tmp/windows && sha256sum --quiet -c sumas.txt)
	bien=$?
	umount /tmp/windows
	return $bien
}
registro_guardado() {
	r=/var/log/pulso-install.log
	[ "$(stat -c '%a %U' $r)" = '600 root' ] || { ls -l $r; return 1; }
	! grep -qF -e "$CLAVE" -e "$FRASE" $r || { echo "una clave quedó anotada en $r"; return 1; }
	# Que no pueda avisarle al escritorio que no se suspenda no importa: de eso
	# se encarga pulso-install.
	! grep ERROR $r | grep -v 'inhibit sleep'
}

# --- el arranque ---------------------------------------------------------------------------
kernels() {
	n=0
	for k in /usr/lib/modules/*; do
		k=${k##*/} n=$((n + 1))
		for f in "/boot/vmlinuz-$k" "/boot/initramfs-$k.img"; do [ -s "$f" ] || { echo "falta $f"; return 1; }; done
		grep -q "vmlinuz-$k " /boot/grub/grub.cfg || { echo "$k no está en el menú"; return 1; }
	done
	[ $n -eq 2 ] || { ls /usr/lib/modules; return 1; }
}
uefi() {
	efibootmgr > /tmp/entradas || return 1
	grep -q "^Boot$(sed -n 's/^BootCurrent: //p' /tmp/entradas)\*\? Pulso" /tmp/entradas || { cat /tmp/entradas; return 1; }
	cmp /boot/efi/EFI/Pulso/grubx64.efi /boot/efi/EFI/BOOT/BOOTX64.EFI
}
servicios_todos() {
	cat /usr/share/pulso/servicios/* > /tmp/servicios
	si "corren los $(wc -l < /tmp/servicios) servicios de la lista, sin caerse" servicios
	es "y ninguno más, aparte de los de Void" "$(find /var/service/ -mindepth 1 -printf '%f\n' | sort | grep -vxF -f /tmp/servicios | seguido)" \
		"agetty-tty1 agetty-tty2 agetty-tty3 agetty-tty4 agetty-tty5 agetty-tty6 udevd "
}

# ----------------------------------------------------------------------------------
decir "INICIO $(uname -r)"
if ! esperar 60 pgrep -x -u "$PERSONA" xfce4-panel || ! esperar 30 pgrep -x -u "$PERSONA" xfdesktop; then
	falla "XFCE no abrió: $(tail -n 8 "/home/$PERSONA/.xsession-errors" /var/log/lightdm/lightdm.log 2>&1 | seguido)"
	foto_del_escritorio sin-escritorio
	decir FIN
	poweroff
	exit
fi
pasa "XFCE abre con la cuenta que se creó"
sleep 8
foto_del_escritorio "escritorio-$VEZ"
es "con el kernel de respaldo" "$(uname -r | sed 's/^6\.12\..*/si/; t; s/.*/no/')" "$([ "$KERNEL" = viejo ] && echo si || echo no)"
es "la próxima vez arranca" "$(grub-editenv - list | grep -E '^(next|saved)_entry=.' | seguido)" "saved_entry=0 "
case $VIDEO in
	seguro) modo_seguro pedido ;;
	*) si "la pantalla usa el controlador de la gráfica" grep -q '(II) modeset(0): ' /var/log/Xorg.0.log ;;
esac
if [ "$MIRAR" = todo ]; then
	idioma "$locale" "$teclado" "$zona" "$descargas"
	es "teclado de la consola" "$(variable KEYMAP /etc/rc.conf)" "$consola"
	si "no queda nada de la live" sin_restos
	si "están los programas de la lista, y ninguno sobra" programas
	si "los archivos de cada paquete están enteros" archivos_enteros
	si "el equipo tiene su propio nombre y su identidad" nombre
	cuenta
	reloj
	si "los discos se montan en orden, y /tmp no gasta memoria" discos
	[ "$CIFRADO" = no ] || si "el disco está cifrado, y abrirlo no pide más de 512 MiB" cifrado
	[ "$WINDOWS" = no ] || si "los archivos de Windows están enteros" windows_entero
	si "queda el registro de la instalación, sin las claves" registro_guardado
	si "los dos kernels están listos y en el menú" kernels
	[ ! -d /sys/firmware/efi ] || si "arranca desde su entrada en la UEFI, y hay una copia en la ruta de todas" uefi
	servicios_todos
	# Para ver que dos equipos no queden con la misma (F0-3).
	dato "machine-id $(cat /etc/machine-id)"
	dato "recién encendido se usan $(usada); en el disco, $(df -h --output=used / | sed -n '2s/ //gp')"
fi
if [ -n "${DESPUES:-}" ]; then
	si "se puede elegir qué arranca la próxima vez" grub-reboot "$DESPUES"
fi
decir FIN
en_sesion xfce4-session-logout --halt --fast
