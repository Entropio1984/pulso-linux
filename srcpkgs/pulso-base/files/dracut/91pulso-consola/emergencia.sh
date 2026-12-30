#!/bin/sh
# Antes de la consola de emergencia de dracut: le devuelve el teclado, que
# tiene Plymouth, y dice qué hacer en el idioma del sistema.
pulso_emergencia() (
	timeout 5 plymouth deactivate
	timeout 5 plymouth quit
	# Con rd.break la pidió alguien que sabe lo que hace.
	! getarg rd.break || return 0

	# shellcheck disable=SC1091 # la escribe dracut
	[ ! -r /etc/locale.conf ] || . /etc/locale.conf
	case ${LANG:-es} in
		es*|C*|POSIX) idioma=es ;;
		pt*) idioma=pt_BR ;;
		*) idioma=en ;;
	esac
	# shellcheck disable=SC2154 # root es de dracut: "block:/dev/..."
	disco=$(readlink -e "${root#block:}")
	if [ -n "$disco" ]; then
		sed "s|@DISCO@|$disco|" "/usr/share/pulso/emergencia/montar.$idioma"
	else
		cat "/usr/share/pulso/emergencia/falta.$idioma"
	fi
) 2> /dev/null
pulso_emergencia
