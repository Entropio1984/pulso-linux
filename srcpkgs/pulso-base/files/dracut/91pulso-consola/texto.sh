#!/bin/sh
# Uno de los textos que dejó hechos module-setup.sh, en el idioma del
# sistema. Uso: pulso-texto NOMBRE [DISCO]
# shellcheck disable=SC1091 # la escribe dracut
[ ! -r /etc/locale.conf ] || . /etc/locale.conf
case ${LANG:-es} in
	es*|C*|POSIX) idioma=es ;;
	pt*) idioma=pt_BR ;;
	*) idioma=en ;;
esac
sed "s|@DISCO@|$2|" "/usr/share/pulso/emergencia/$1.$idioma"
