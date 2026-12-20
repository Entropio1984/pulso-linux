#!/bin/sh
# Lo lee el init de dracut con "." (no puede usar exit). Solo en la CI.
# Anota también la memoria de plymouthd con el tema ya cargado.
read -r _pulso_t _ < /proc/uptime
_pulso_mem=
if read -r _pulso_pid < /run/plymouth/pid 2> /dev/null; then
	while read -r _pulso_k _pulso_v _; do
		[ "$_pulso_k" = "VmRSS:" ] && _pulso_mem="; plymouthd usa $_pulso_v KiB"
	done < "/proc/$_pulso_pid/status"
fi
echo "PULSO-PRUEBA DIAG initramfs t=$_pulso_t montó la raíz y pasa a runit (pre-pivot)$_pulso_mem" > /dev/ttyS0 2> /dev/null
