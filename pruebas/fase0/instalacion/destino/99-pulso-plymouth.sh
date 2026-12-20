# shellcheck shell=sh
# Pulso Linux (prueba de la fase 0, notas 2.5): una de las dos formas de
# cerrar Plymouth, al final de la etapa 1 de runit. En la otra no se hace
# nada aquí y LightDM lo cierra al arrancar. El agente de la prueba
# elige cuál en cada arranque. Este archivo se lee con "." desde
# /etc/runit/1: no puede usar exit.
_pulso_salida=$(cat /var/lib/pulso-prueba/plymouth-salida 2>/dev/null || echo etapa1)
if [ "$_pulso_salida" = etapa1 ] && command -v plymouth >/dev/null 2>&1 &&
	plymouth --ping 2>/dev/null; then
	msg "Cerrando la pantalla de arranque (Plymouth)..."
	plymouth quit --retain-splash
fi
unset _pulso_salida
