# shellcheck shell=sh
# Red dentro del destino mientras instala (notas 1.3, #66 del plan).
# Prototipo de la fase 0 para cuando la instalación baje paquetes (los
# controladores de NVIDIA, fase 2); lo revisa F0-4
# (pruebas/fase0/f0-4-resolv.sh). Se carga con ".".
#
# resolv_poner RAIZ     guarda el /etc/resolv.conf del destino tal cual
#                       (cp -P: puede ser un enlace) y pone el contenido
#                       efectivo del de la live (cp -L).
# resolv_devolver RAIZ  deja el del destino como estaba. Sirve también
#                       para restos de un intento anterior que murió sin
#                       devolverlo (SIGKILL no corre el trap).
#
# Orden pensado para que un corte en cualquier punto se pueda deshacer:
# primero la copia (con nombre temporal y mv), después la marca, y recién
# entonces se toca resolv.conf. Sin marca no se toca nada al devolver.

RESOLV_COPIA=etc/resolv.conf.pulso-guardado
RESOLV_MARCA=etc/resolv.conf.pulso-marca

resolv_devolver() {
	_r=$1
	[ -f "$_r/$RESOLV_MARCA" ] || { rm -f "$_r/$RESOLV_COPIA.tmp"; return 0; }
	if [ "$(cat "$_r/$RESOLV_MARCA")" = existia ]; then
		# mv conserva un enlace simbólico tal cual.
		mv -f "$_r/$RESOLV_COPIA" "$_r/etc/resolv.conf"
	else
		rm -f "$_r/etc/resolv.conf"
	fi
	rm -f "$_r/$RESOLV_MARCA" "$_r/$RESOLV_COPIA" "$_r/$RESOLV_COPIA.tmp"
}

resolv_poner() {
	_r=$1
	_origen=${2:-/etc/resolv.conf}
	resolv_devolver "$_r"
	if [ -e "$_r/etc/resolv.conf" ] || [ -L "$_r/etc/resolv.conf" ]; then
		cp -P "$_r/etc/resolv.conf" "$_r/$RESOLV_COPIA.tmp"
		mv -f "$_r/$RESOLV_COPIA.tmp" "$_r/$RESOLV_COPIA"
		echo existia > "$_r/$RESOLV_MARCA.tmp"
	else
		echo no-existia > "$_r/$RESOLV_MARCA.tmp"
	fi
	mv -f "$_r/$RESOLV_MARCA.tmp" "$_r/$RESOLV_MARCA"
	rm -f "$_r/etc/resolv.conf"
	cp -L "$_origen" "$_r/etc/resolv.conf"
}
