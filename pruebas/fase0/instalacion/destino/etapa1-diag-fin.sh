# shellcheck shell=sh
# Solo en la CI de la fase 0: marca el final de la etapa 1 de runit, antes
# de que se cierre Plymouth (99-pulso-plymouth.sh), y anota para el agente
# lo más que llegó a usar de memoria, en KiB, y su prioridad. Se instala
# como core-services/98-pulso-prueba-diag.sh.
read -r _pulso_t _ < /proc/uptime
echo "PULSO-PRUEBA DIAG etapa1 t=$_pulso_t termina; mapper: $(ls /dev/mapper 2>/dev/null | tr '\n' ' ')" > /dev/ttyS0 2>/dev/null
if read -r _pulso_p < /run/plymouth/pid && [ -d "/proc/$_pulso_p" ]; then
	echo "$(awk '/^VmHWM:/ { print $2 }' "/proc/$_pulso_p/status") $(ps -o ni= -p "$_pulso_p")" > /run/pulso-prueba-plymouth
fi 2>/dev/null
