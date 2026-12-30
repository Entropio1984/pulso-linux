#!/bin/sh
# Con una BIOS, si ningún controlador toma la gráfica (en el modo gráfico
# seguro, o porque el kernel no la conoce), no hay dónde dibujar la
# animación, y la pantalla quedaba negra hasta el escritorio. Aquí se cierra
# Plymouth, que a los 8 segundos borraría la consola, y en ella queda un
# aviso y lo que diga el arranque. Corre cuando los controladores ya
# cargaron, y antes de que dracut pida la clave del disco.
if [ ! -e /dev/dri ] && [ ! -e /dev/fb0 ] && [ ! -e /tmp/pulso-sin-animacion ]; then
	: > /tmp/pulso-sin-animacion
	timeout 5 plymouth quit 2> /dev/null
	{
		/usr/libexec/pulso-texto arranque
		! getarg rd.luks.uuid= > /dev/null || /usr/libexec/pulso-texto clave
	} > /dev/tty1
fi
