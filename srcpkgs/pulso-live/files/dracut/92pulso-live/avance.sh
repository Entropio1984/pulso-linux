#!/bin/sh
# Cuánto va de la copia a la memoria: una barra en la animación o, si no hay
# dónde dibujarla (modo gráfico seguro en una BIOS), un porcentaje en la
# consola. A tty1 y no a /dev/console, que con Plymouth no se ve.
#
# Uso: pulso-avance MIB_EN_TOTAL
total=$1 antes=
mostrar() {
	if [ -e /dev/dri ] || [ -e /dev/fb0 ]; then
		plymouth system-update --progress="$1"
	else
		printf '\r%s %s%%' "$texto" "$1" > /dev/tty1
	fi
}
texto=$(/usr/libexec/pulso-texto copia)
# La copia la hace dracut (dmsquash-live-root), que al terminar crea la
# carpeta squashfs. Si /run/initramfs no está, ya arrancó el sistema.
while [ -d /run/initramfs ] && [ ! -d /run/initramfs/squashfs ]; do
	if [ -e /run/initramfs/squashed.img ]; then
		va=$(($(stat -c %s /run/initramfs/squashed.img) / 10486 / total))
		[ "$va" -le 100 ] || va=100
		if [ "$va" != "$antes" ]; then
			antes=$va
			mostrar "$va"
		fi
	fi
	sleep 0.5
done
[ -z "$antes" ] || mostrar 100
