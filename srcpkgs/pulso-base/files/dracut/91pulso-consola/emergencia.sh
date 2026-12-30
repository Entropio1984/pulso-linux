#!/bin/sh
# Antes de la consola de emergencia de dracut: le devuelve el teclado, que
# tiene Plymouth, y dice qué hacer en el idioma del sistema.
pulso_emergencia() (
	timeout 5 plymouth deactivate
	timeout 5 plymouth quit
	# Con rd.break la pidió alguien que sabe lo que hace.
	! getarg rd.break || return 0

	# shellcheck disable=SC2154 # root es de dracut: "block:/dev/..."
	disco=$(readlink -e "${root#block:}")
	if [ -n "$disco" ]; then
		/usr/libexec/pulso-texto montar "$disco"
	else
		/usr/libexec/pulso-texto falta
	fi
) 2> /dev/null
pulso_emergencia
