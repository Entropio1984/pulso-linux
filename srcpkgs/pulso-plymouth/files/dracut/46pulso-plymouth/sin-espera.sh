#!/bin/sh
# Sin controlador de video, Plymouth dibuja en la pantalla que dejó encendida
# la UEFI, pero antes espera 8 segundos por si aparece uno. En el modo
# gráfico seguro no va a aparecer, y un equipo rápido terminaba de arrancar
# sin mostrar la animación. No puede ser 0: Plymouth se cierra.
if [ -e /dev/fb0 ] && { [ "$(getarg pulso.video=)" = seguro ] || getargbool 0 nomodeset; }; then
	sed -i '/^\[Daemon\]/a DeviceTimeout=0.1' /etc/plymouth/plymouthd.conf
fi
