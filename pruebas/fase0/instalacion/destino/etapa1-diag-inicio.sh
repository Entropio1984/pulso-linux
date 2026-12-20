# shellcheck shell=sh
# Solo en la CI de la fase 0 (como dracut/99pulsoprueba): marca en la
# consola serie que empezó la etapa 1 de runit y, si no llega a la etapa 2
# (runsvdir), cada 30 s la lista de procesos con dónde espera cada uno en
# el kernel. Se instala como core-services/00-pulso-prueba-diag.sh; /etc/runit/1
# lo lee con ".": no puede usar exit.
read -r _pulso_t _ < /proc/uptime
echo "PULSO-PRUEBA DIAG etapa1 t=$_pulso_t empieza" > /dev/ttyS0 2>/dev/null
(
	_pulso_n=0
	sleep 30
	while [ "$_pulso_n" -lt 12 ] && ! pgrep -x runsvdir > /dev/null 2>&1; do
		read -r _pulso_t _ < /proc/uptime
		echo "PULSO-PRUEBA DIAG etapa1 t=$_pulso_t sigue; montado: $(awk '{ print $2 }' /proc/mounts 2>/dev/null | tr '\n' ' ')procesos: $(ps -eo pid=,stat=,wchan:24=,args= 2>/dev/null | grep -v ' \[' | tr -s ' ' | tr '\n' ';')" > /dev/ttyS0 2>/dev/null
		_pulso_n=$((_pulso_n + 1))
		sleep 30
	done
) &
