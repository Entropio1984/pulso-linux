# shellcheck shell=sh
# Con la animación delante no se ve la consola, y las teclas van a parar a
# ella. Se quita antes de lo que en Void pide algo en texto durante la
# etapa 1. Va primero, para que lo de aquí valga en los demás.
pulso_mostrar_consola() {
	# Quita la animación y escribe lo que se dijo hasta ahora; le devuelve
	# el teclado a la consola; y termina. Sin lo segundo, la consola queda
	# sin mostrar lo que se teclea.
	timeout 5 plymouth hide-splash
	timeout 5 plymouth deactivate
	timeout 5 plymouth quit
} 2> /dev/null

# La consola de emergencia, si un disco no se puede revisar o montar. Es la
# de Void, con una explicación en el idioma del sistema.
emergency_shell() {
	pulso_mostrar_consola
	(
		# shellcheck disable=SC1091
		[ ! -r /etc/locale.conf ] || . /etc/locale.conf
		export LANG
		/usr/libexec/pulso/aviso-emergencia montar "$(readlink -f "$(findmnt -n -o SOURCE /)")"
	)
	(
		# shellcheck disable=SC1091 # es de runit-void
		. /etc/runit/functions
		emergency_shell
	)
}

# La clave de otros discos cifrados. El del sistema ya lo abrió dracut, con
# la clave escrita en la propia animación.
if [ -r /etc/crypttab ]; then
	awk '!/^#/ && (NF == 2 || $3 == "none") { print $1 }' /etc/crypttab |
		while read -r disco; do
			[ -e "/dev/mapper/$disco" ] || { pulso_mostrar_consola; break; }
		done
fi
