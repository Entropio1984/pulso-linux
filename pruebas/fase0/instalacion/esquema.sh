# shellcheck shell=sh
# Qué esquema de disco quedó para el sistema instalado (notas 2.4, #52 del
# plan). Prototipo de la fase 0: lo usan post-copia-anfitrion.sh (antes
# de entrar al chroot) y la prueba F0-12 (pruebas/fase0/f0-12-esquemas.sh).
# Se carga con ".".
#
# La versión 1 solo prueba dos esquemas: ext4, y ext4 dentro de LUKS con
# /boot ext4 aparte y sin cifrar (GRUB escribe ahí grubenv). El
# particionado manual de Calamares deja armar otros (un grupo LVM que ya
# estaba en el disco, Btrfs si la live trae btrfs-progs, /boot cifrada):
# con esos la instalación sigue, pero sin el arranque de prueba de un
# kernel nuevo (grub-reboot), y se avisa.
#
# esquema RAIZ   imprime "ext4", "ext4+luks" o "no-soportado: motivo".

_esq_fuente() { findmnt -n -o SOURCE --mountpoint "$1" 2>/dev/null | head -n 1; }
_esq_tipo() { findmnt -n -o FSTYPE --mountpoint "$1" 2>/dev/null | head -n 1; }
# El dispositivo y todo lo que lo sostiene (lsblk -s va de arriba hacia
# abajo): part, crypt, lvm, raid1, loop, disk...
_esq_cadena() { lsblk -s -n -r -o TYPE "$1" 2>/dev/null | sort -u | tr '\n' ' '; }

esquema() {
	_r=$1
	_f=$(_esq_fuente "$_r")
	[ -n "$_f" ] || { echo "no-soportado: $_r no es un punto de montaje"; return 0; }
	_t=$(_esq_tipo "$_r")
	[ "$_t" = ext4 ] || { echo "no-soportado: la raíz es $_t (solo ext4)"; return 0; }
	_c=" $(_esq_cadena "$_f")"
	case $_c in
	*" lvm "*) echo "no-soportado: la raíz está en LVM"; return 0 ;;
	*" raid"* | *" md "*) echo "no-soportado: la raíz está en RAID"; return 0 ;;
	esac
	_cifrada=no
	case $_c in *" crypt "*) _cifrada=si ;; esac
	if mountpoint -q "$_r/boot"; then
		_bt=$(_esq_tipo "$_r/boot")
		[ "$_bt" = ext4 ] || { echo "no-soportado: /boot es $_bt (solo ext4)"; return 0; }
		_bc=" $(_esq_cadena "$(_esq_fuente "$_r/boot")")"
		case $_bc in
		*" crypt "*) echo "no-soportado: /boot está cifrada (GRUB no puede escribir grubenv)"; return 0 ;;
		*" lvm "*) echo "no-soportado: /boot está en LVM"; return 0 ;;
		*" raid"* | *" md "*) echo "no-soportado: /boot está en RAID"; return 0 ;;
		esac
	elif [ "$_cifrada" = si ]; then
		echo "no-soportado: raíz cifrada sin /boot aparte (GRUB no puede escribir grubenv)"
		return 0
	fi
	if [ "$_cifrada" = si ]; then echo "ext4+luks"; else echo "ext4"; fi
}
