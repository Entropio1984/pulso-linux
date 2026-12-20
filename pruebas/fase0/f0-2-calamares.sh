#!/bin/bash
# F0-2 (primera parte): el pulso-calamares compilado con xbps-src se
# instala en un Void limpio con sus dependencias, enlaza todas sus
# bibliotecas, arranca sin pantalla (Qt "offscreen") y trae los módulos
# que Pulso necesita (unpackfs sí; localecfg y los de systemd/OpenRC no).
# La instalación completa en QEMU es la segunda parte.
#
# Corre como root en un contenedor de Void preparado con
#   sh ci/preparar-void.sh bash
set -uo pipefail
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=comun.sh
. "$RAIZ/pruebas/fase0/comun.sh"
iniciar_prueba f0-2

BIN=$RAIZ/salida/void-packages/hostdir/binpkgs
if xbps-install -y -R "$BIN" pulso-calamares > /tmp/f0-2-instalar.txt 2>&1; then
	pasa "pulso-calamares $(xbps-query -p pkgver pulso-calamares | sed 's/^pulso-calamares-//') se instala con sus dependencias de Void"
else
	cat /tmp/f0-2-instalar.txt
	falla "pulso-calamares no se instala"
	terminar_prueba
fi
tail -n 5 /tmp/f0-2-instalar.txt

faltan=$( { ldd /usr/bin/calamares; find /usr/lib/calamares -name '*.so' -exec ldd {} \; ; } 2>/dev/null | grep "not found" | sort -u)
if [ -z "$faltan" ]; then
	pasa "calamares y sus módulos encuentran todas sus bibliotecas (ldd)"
else
	falla "bibliotecas que no se encuentran: $(echo "$faltan" | tr '\n' ' ')"
fi

version=$(QT_QPA_PLATFORM=offscreen timeout 60 calamares --version 2>&1 | tail -n 1)
if grep -q "$CALAMARES_VERSION" <<< "$version"; then
	pasa "calamares --version arranca sin pantalla: $version"
else
	falla "calamares --version no responde como se esperaba: $version"
fi

antes=$FALLAS
modulos=$(ls /usr/lib/calamares/modules 2>/dev/null | tr '\n' ' ')
dato "módulos instalados: $modulos"
for m in unpackfs machineid fstab locale keyboard hwclock users displaymanager bootloader umount partition mount shellprocess; do
	[ -d "/usr/lib/calamares/modules/$m" ] || falla "falta el módulo $m"
done
for m in localecfg services-systemd services-openrc initcpio dracut; do
	[ -d "/usr/lib/calamares/modules/$m" ] && falla "sobra el módulo $m (debía quedar fuera)"
done
[ "$FALLAS" = "$antes" ] && pasa "están los módulos de la secuencia de las notas (1.1) y no los que se excluyeron"

# El módulo machineid con systemd: false no debe llamar a
# systemd-machine-id-setup (no existe en Void).
command -v systemd-machine-id-setup >/dev/null && dato "systemd-machine-id-setup existe" \
	|| dato "systemd-machine-id-setup no existe en Void: machineid debe ir con systemd: false"
terminar_prueba
