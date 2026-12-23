#!/bin/sh
# xbps-install con reintentos, para void-mklive (XBPS_INSTALL_CMD). xbps
# baja todos los paquetes antes de instalar y corta la transacción entera
# si uno falla: un corte del espejo en un paquete de cientos tiraba la
# construcción de la ISO. Lo ya bajado queda en la caché (-c), así que
# reintentar solo pide lo que falta. Un error que no es de red falla
# igual las tres veces y se informa.
intento=1
while :; do
	xbps-install "$@"
	estado=$?
	if [ "$estado" -eq 0 ] || [ "$intento" -ge 3 ]; then
		exit "$estado"
	fi
	echo "xbps-install falló (código $estado, intento $intento de 3); se reintenta" >&2
	sleep $((intento * ${PULSO_ESPERA_REINTENTO:-15}))
	intento=$((intento + 1))
done
