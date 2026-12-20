# shellcheck shell=sh
# Kernels y entradas de GRUB (lo usan pulsofinal.sh y el agente). Se
# carga con ".".

# Paquete del kernel al que apunta un metapaquete: linux -> linux6.18.
kernel_paquete() {
	xbps-query -x "$1" 2>/dev/null | sed -n 's/^\(linux[0-9][0-9.]*\)[<>=].*/\1/p' | head -n 1
}

# Versión del kernel de un metapaquete, como la usa /boot: 6.18.5_1.
kernel_version() {
	_kp=$(kernel_paquete "$1")
	[ -n "$_kp" ] && xbps-query -p pkgver "$_kp" | sed "s/^$_kp-//"
}

# Identificador de GRUB de un kernel, en la forma que aceptan
# grub-reboot y grub-set-default ("submenú>entrada"). Es la función
# entrada() de lazaro-kernel, buscando por versión.
grub_entrada() {
	awk -v s="-$1-advanced-" '
		function id(l,   r) {
			if (match(l, /\$menuentry_id_option '\''[^'\'']*'\''/)) {
				r = substr(l, RSTART, RLENGTH); sub(/^[^'\'']*'\''/, "", r); sub(/'\''$/, "", r); return r
			}
			return ""
		}
		/^[[:space:]]*submenu / { sub_id = id($0); next }
		/^}/ { sub_id = "" }
		/^[[:space:]]*menuentry / {
			e = id($0)
			if (index(e, s) && e !~ /recovery/) { print (sub_id != "" ? sub_id ">" : "") e; exit }
		}' "${GRUB_CFG:-/boot/grub/grub.cfg}"
}
