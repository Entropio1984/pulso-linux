# shellcheck shell=sh
# Solo en el sistema en vivo. Va antes de 03-console-setup.sh, que pone el
# teclado de la consola con lo que diga rc.conf: por eso se vuelve a leer.
if grep -q 'root=live:' /proc/cmdline; then
	/usr/libexec/pulso-live/preparar
	# shellcheck disable=SC1091
	. /etc/rc.conf
fi
