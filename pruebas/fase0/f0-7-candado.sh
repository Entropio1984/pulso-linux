#!/bin/bash
# F0-7: el candado de los motores (notas 2.1).
# - Un hijo del motor que hereda el descriptor 9 no se traba contra su
#   padre; otro proceso sí espera.
# - El descriptor no cruza pkexec en Void (por eso el candado lo toma el
#   motor root y nunca la ventana).
#
# Corre como root en un contenedor de Void preparado con
#   sh ci/preparar-void.sh bash dbus polkit util-linux shadow
set -uo pipefail
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=comun.sh
. "$RAIZ/pruebas/fase0/comun.sh"
iniciar_prueba f0-7
LIB=$RAIZ/pruebas/fase0/candado.sh
export CANDADO=/run/pulso-pkg.lock
rm -f "$CANDADO"

# --- Hijos del motor -------------------------------------------------------------
# El "motor" toma el candado y, con él puesto, lanza tres procesos.
salida=$(sh -c '
	. "$1"
	tomar_candado 5 || { echo "motor: no pudo tomar el candado"; exit 1; }
	t0=$(date +%s)
	sh -c ". \"$1\"; tomar_candado 3 && echo hijo-tomo || echo hijo-espero" 
	echo "hijo: $(( $(date +%s) - t0 )) s"
	t0=$(date +%s)
	sh -c "exec 9>&-; . \"$1\"; tomar_candado 2 && echo ajeno-tomo || echo ajeno-espero"
	echo "ajeno: $(( $(date +%s) - t0 )) s"
	sh -c "flock -w 2 \"$CANDADO\" true && echo reabre-tomo || echo reabre-espero"
' sh "$LIB" 2>&1)
echo "$salida"
case $salida in
*hijo-tomo*"hijo: 0 s"* | *hijo-tomo*"hijo: 1 s"*) pasa "un hijo que hereda el descriptor 9 no se traba contra su padre" ;;
*) falla "el hijo del motor no siguió de largo: $(echo "$salida" | tr '\n' ' ')" ;;
esac
case $salida in
*ajeno-espero*) pasa "un proceso sin el descriptor espera al candado y se rinde a los 2 s" ;;
*) falla "un proceso sin el descriptor tomó el candado con el motor adentro" ;;
esac
case $salida in
*reabre-espero*) dato "un hijo que abre el archivo de nuevo y llama a flock se traba contra su padre (por eso se revisa el 9 antes)" ;;
*) dato "flock sobre el archivo reabierto no esperó: $(echo "$salida" | tr '\n' ' ')" ;;
esac

# --- pkexec ----------------------------------------------------------------------
# polkit necesita el bus del sistema y polkitd; una regla deja que el
# usuario de la prueba use pkexec sin contraseña.
id prueba >/dev/null 2>&1 || useradd -m prueba
mkdir -p /run/dbus /etc/polkit-1/rules.d
dbus-uuidgen --ensure
dbus-daemon --system --fork
cat > /etc/polkit-1/rules.d/49-pulso-prueba.rules <<'REGLA'
polkit.addRule(function (action, subject) {
    if (action.id == "org.freedesktop.policykit.exec" && subject.user == "prueba")
        return polkit.Result.YES;
});
REGLA
polkitd=$(ls /usr/lib/polkit-1/polkitd /usr/libexec/polkitd /usr/libexec/polkit-1/polkitd 2>/dev/null | head -n 1)
"$polkitd" --no-debug > /tmp/polkitd.log 2>&1 &
sleep 2
dato "pkexec: $(pkexec --version 2>&1 | head -n 1); polkitd: ${polkitd:-no está}"
touch "$CANDADO"
chmod 666 "$CANDADO"
salida=$(su prueba -s /bin/sh -c "
	export SHELL=/bin/sh
	exec 9>> '$CANDADO'
	echo \"antes de pkexec: \$(ls /proc/self/fd | tr '\n' ' ')\"
	pkexec /bin/sh -c 'echo \"después de pkexec (uid \$(id -u)): \$(ls /proc/self/fd | tr \"\\n\" \" \")\"'
" 2>&1)
echo "$salida"
despues=$(grep 'después de pkexec (uid 0)' <<< "$salida")
if [ -n "$despues" ]; then
	if grep -qw 9 <<< "${despues#*:}"; then
		falla "el descriptor 9 cruzó pkexec"
	else
		pasa "el descriptor 9 no cruza pkexec: el candado lo tiene que tomar el motor root"
	fi
else
	dudosa "pkexec no llegó a correr como root: $(echo "$salida" | tr '\n' ' ' | cut -c1-300); polkitd: $(tail -n 3 /tmp/polkitd.log | tr '\n' ' ')"
fi
terminar_prueba
