#!/bin/bash
# F0-10: carga nvidia_drv.so en el Xorg de Void, sin tarjeta NVIDIA. El
# cargador de módulos de Xorg compara la ABI del controlador con la del
# servidor al cargarlo, antes de abrir la consola o buscar el hardware;
# después Xorg termina con "no screens found", que aquí es lo esperado.
# Con -seat seat1 Xorg no toca las consolas virtuales del anfitrión.
#
# Uso: bash xorg-abi.sh ETIQUETA DIRECTORIO_DE_MODULOS DIRECTORIO_DE_SALIDA
# Escribe su resultado en DIRECTORIO_DE_SALIDA/resultado.txt y termina
# con 1 si el controlador no pasa.
set -uo pipefail
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=comun.sh
. "$RAIZ/pruebas/fase0/comun.sh"
# shellcheck disable=SC2034  # las usan pasa/falla/dudosa de comun.sh
PRUEBA=f0-10
# shellcheck disable=SC2034
DIR_PRUEBA=$3
FALLAS=0
etiqueta=$1
modulos=$2
salida=$3

conf=$(mktemp)
registro=$salida/Xorg-$etiqueta.log
cat > "$conf" <<'EOF'
Section "ServerFlags"
	Option "AutoAddDevices" "false"
	Option "AutoAddGPU" "false"
	Option "AutoBindGPU" "false"
EndSection
Section "Device"
	Identifier "nvidia"
	Driver "nvidia"
EndSection
Section "Screen"
	Identifier "pantalla"
	Device "nvidia"
EndSection
EOF

timeout 60 Xorg :99 -seat seat1 -config "$conf" -logfile "$registro" \
	-modulepath "$modulos,/usr/lib/xorg/modules" -nolisten tcp -noreset \
	> "$salida/Xorg-$etiqueta.salida" 2>&1
echo "Xorg ($etiqueta) terminó con código $?"
grep -E "LoadModule: \"nvidia\"|nvidia_drv.so|Module nvidia:|ABI class|NVIDIA dlloader|doesn't match|mismatch|Failed to load module \"nvidia\"|no screens found" "$registro" || true

if grep -q "doesn't match the server's version\|Failed to load module \"nvidia\"" "$registro"; then
	falla "F0-10: Xorg rechazó nvidia_drv.so de la $etiqueta (ver Xorg-$etiqueta.log)"
elif grep -q "Module nvidia: vendor=\"NVIDIA Corporation\"" "$registro"; then
	version=$(grep -o "NVIDIA dlloader X Driver *[0-9.]*" "$registro" | head -n 1)
	pasa "F0-10: el Xorg de Void cargó nvidia_drv.so de la $etiqueta sin error de ABI (${version:-sin versión en el registro})"
else
	dudosa "F0-10: Xorg no llegó a cargar nvidia_drv.so de la $etiqueta (ver Xorg-$etiqueta.log)"
fi
exit "$FALLAS"
