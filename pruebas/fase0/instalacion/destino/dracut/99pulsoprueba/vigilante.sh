#!/bin/sh
# Lo lee el init de dracut con "." (no puede usar exit). Solo en la CI de
# la fase 0: ver module-setup.sh.
pulso_diag() {
	read -r _pulso_t _ < /proc/uptime
	echo "PULSO-PRUEBA DIAG initramfs t=$_pulso_t $*" > /dev/ttyS0 2> /dev/null
}
pulso_procesos() {
	for _pulso_d in /proc/[0-9]*; do
		_pulso_c=$(tr '\0' ' ' < "$_pulso_d/cmdline" 2> /dev/null)
		[ -n "$_pulso_c" ] || continue
		_pulso_w=
		read -r _pulso_w < "$_pulso_d/wchan" 2> /dev/null
		printf '%s [%s] %s; ' "${_pulso_d#/proc/}" "${_pulso_w:-?}" "$_pulso_c"
	done
}
pulso_diag "empieza (pre-trigger)"
# Se va solo cuando switch_root borra el initramfs (ya no está
# dracut-lib.sh) o a los 7 minutos.
(
	_pulso_n=0
	sleep 20
	while [ "$_pulso_n" -lt 21 ] && [ -e /lib/dracut-lib.sh ]; do
		pulso_diag "sigue en el initramfs; mapper: $(ls /dev/mapper 2> /dev/null | tr '\n' ' ')| procesos: $(pulso_procesos)"
		_pulso_n=$((_pulso_n + 1))
		sleep 20
	done
) &
