#!/bin/bash
# F0-9 y F0-10: el nvidia470 de Pulso (revision >= 100, parches de Lázaro)
# reemplaza al de Void, incluido -libs-32bit, gracias a 00-pulso.conf;
# su módulo compila con DKMS para cada kernel de NVIDIA470_KERNELS; y los
# controladores 470 y 580 pasan el control de ABI del Xorg de Void.
#
# Corre como root en un contenedor de Void recién preparado con
#   sh ci/preparar-void.sh bash curl zstd void-repo-nonfree \
#      void-repo-multilib void-repo-multilib-nonfree
# y con los paquetes ya compilados en salida/void-packages/hostdir.
#
# Los artefactos de la CI no siempre se pueden bajar: lo importante
# (resultado de DKMS por kernel, avisos de objtool) se escribe también
# en el registro del trabajo.
set -uo pipefail
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=comun.sh
. "$RAIZ/pruebas/fase0/comun.sh"
iniciar_prueba f0-9

BIN=$RAIZ/salida/void-packages/hostdir/binpkgs
NV=470.256.02
REV=$(sed -n 's/^revision=//p' "$RAIZ/srcpkgs/nvidia470/template")
# Los seis paquetes que salen de la plantilla. nvidia470-opencl no lo
# arrastra nada: se pide aparte.
PAQS="nvidia470 nvidia470-libs nvidia470-gtklibs nvidia470-dkms nvidia470-opencl nvidia470-libs-32bit"
PEDIDOS="nvidia470 nvidia470-libs-32bit nvidia470-opencl"
NPAQS=$(echo "$PAQS" | wc -w)

pulso_activo() {
	cat > /etc/xbps.d/00-pulso.conf <<-EOF
	repository=$BIN/nonfree
	repository=$BIN/multilib/nonfree
	EOF
	xbps-install -S >/dev/null
}
pulso_inactivo() {
	rm -f /etc/xbps.d/00-pulso.conf
	xbps-install -S >/dev/null
}

versiones_instaladas() {
	for p in $PAQS; do xbps-query -p pkgver "$p" 2>/dev/null || echo "$p (no instalado)"; done
}

# Resultado del disparador de DKMS de Void ("Building DKMS module ... for
# kernel-X... done." o "FAILED!") para cada kernel, leído de la salida de
# xbps-install. Imprime "kver resultado" por línea.
dkms_del_disparador() {
	sed -n "s/^Building DKMS module 'nvidia-$NV' for kernel-\([^.]*\.[^ ]*\)\.\.\. \(.*\)$/\1 \2/p" "$1"
}

# --- 0. Encabezados de todos los kernels antes de cualquier nvidia470,
# para que el disparador de DKMS compile para todos desde el principio.
cabeceras=""
for k in $NVIDIA470_KERNELS; do cabeceras="$cabeceras $k-headers"; done
# shellcheck disable=SC2086
if ! xbps-install -y $cabeceras > /tmp/f0-9-cabeceras.txt 2>&1; then
	cat /tmp/f0-9-cabeceras.txt
	falla "no se pudieron instalar$cabeceras"
fi
kvers=""
for k in $NVIDIA470_KERNELS; do
	kver=$(xbps-query -p pkgver "$k-headers" 2>/dev/null | sed "s/^$k-headers-//")
	if [ -n "$kver" ]; then
		kvers="$kvers $kver"
		dato "$k: encabezados $kver"
	else
		falla "$k: sin encabezados instalados"
	fi
done

# --- 1. Instalación nueva: con 00-pulso.conf, xbps elige el de Pulso.
pulso_activo
xbps-query -L
# shellcheck disable=SC2086
plan=$(xbps-install -n $PEDIDOS)
echo "$plan"
malos=$(echo "$plan" | awk -v fin="_$REV\$" '$1 ~ /^nvidia470/ && ($1 !~ fin || $4 !~ /binpkgs/)')
cuantos=$(echo "$plan" | awk '$1 ~ /^nvidia470/' | wc -l)
if [ "$cuantos" -eq "$NPAQS" ] && [ -z "$malos" ]; then
	pasa "instalación nueva: los $cuantos paquetes nvidia470* salen del repositorio de Pulso con revision=$REV"
else
	falla "instalación nueva: $cuantos de $NPAQS paquetes nvidia470* en el plan; fuera de lo esperado: ${malos:-ninguno}"
fi

# --- 2. Equipo que ya tenía el de Void: al activar Pulso, -u lo reemplaza.
pulso_inactivo
dato "nvidia470 en Void: $(version_elegida nvidia470)"
# shellcheck disable=SC2086
if xbps-install -y $PEDIDOS > /tmp/f0-9-void.txt 2>&1; then
	echo "--- instalado desde Void:"; versiones_instaladas
else
	cat /tmp/f0-9-void.txt
	falla "no se pudo instalar el nvidia470 de Void (punto de partida de la prueba)"
fi
# Dato para el informe: ¿compila el nvidia470 de Void, sin los parches de
# Lázaro, con cada kernel? (Void solo trae parches hasta 6.12.)
grep -E "DKMS|FAILED" /tmp/f0-9-void.txt
dkms_del_disparador /tmp/f0-9-void.txt | while read -r kver res; do
	dato "nvidia470 de Void ($(xbps-query -p pkgver nvidia470-dkms 2>/dev/null)), DKMS con kernel $kver: $res"
done

pulso_activo
xbps-install -nu
if xbps-install -yu > /tmp/f0-9-cambio.txt 2>&1; then
	cat /tmp/f0-9-cambio.txt
	echo "--- después de activar 00-pulso.conf y actualizar:"; versiones_instaladas | tee /tmp/f0-9-vers.txt
	if ! grep -v "_$REV\$" /tmp/f0-9-vers.txt | grep . >/dev/null; then
		pasa "reemplazo: xbps-install -u cambió los $NPAQS paquetes de Void por los de Pulso (incluido -libs-32bit), sin choques"
	else
		falla "reemplazo: quedaron paquetes sin revision=$REV: $(grep -v "_$REV\$" /tmp/f0-9-vers.txt | tr '\n' ' ')"
	fi
else
	cat /tmp/f0-9-cambio.txt
	falla "reemplazo: xbps-install -u falló al cambiar al nvidia470 de Pulso"
fi
[ -e /usr/lib32/libGLX_nvidia.so.0 ] && pasa "-libs-32bit: /usr/lib32/libGLX_nvidia.so.0 instalado" \
	|| falla "-libs-32bit: falta /usr/lib32/libGLX_nvidia.so.0"
# El disparador de DKMS es el camino de un equipo de verdad al actualizar.
for kver in $kvers; do
	res=$(dkms_del_disparador /tmp/f0-9-cambio.txt | awk -v k="$kver" '$1 == k { $1 = ""; sub(/^ /, ""); print }')
	if [ "$res" = "done." ]; then
		pasa "disparador de DKMS al actualizar al de Pulso: kernel $kver compilado"
	else
		falla "disparador de DKMS al actualizar al de Pulso: kernel $kver: ${res:-sin línea de compilación}"
	fi
done
dkms status -m nvidia 2>&1 | sed 's/^/dkms status: /'

# --- 3. DKMS a mano contra cada kernel, forzando la compilación, para
# medir el tiempo y guardar make.log.
for kver in $kvers; do
	echo "::group::DKMS nvidia $NV para $kver"
	registro=$DIR_PRUEBA/dkms-$kver.log
	inicio=$(date +%s)
	if dkms build --force -m nvidia -v "$NV" -k "$kver" > "$registro" 2>&1 &&
	   dkms install --force -m nvidia -v "$NV" -k "$kver" >> "$registro" 2>&1; then
		ok=1
	else
		ok=0
	fi
	segundos=$(( $(date +%s) - inicio ))
	# dkms deja make.log en build/ (falla) o en <kver>/x86_64/log (éxito).
	make_log=""
	for m in /var/lib/dkms/nvidia/$NV/build/make.log /var/lib/dkms/nvidia/$NV/$kver/x86_64/log/make.log; do
		if [ -f "$m" ]; then
			cp "$m" "$DIR_PRUEBA/make-$kver.log"
			make_log=$DIR_PRUEBA/make-$kver.log
		fi
	done
	tail -n 40 "$registro"
	echo "::endgroup::"
	modulos=$(find "/usr/lib/modules/$kver" -name 'nvidia*.ko*' -printf '%f ' 2>/dev/null)
	n=$(echo "$modulos" | wc -w)
	# Avisos reales de objtool ("archivo.o: warning: objtool: ..."), no
	# cualquier línea que nombre objtool.
	objtool=0
	if [ -n "$make_log" ]; then
		objtool=$(grep -c "warning: objtool:" "$make_log" || true)
		if [ "$objtool" -gt 0 ]; then
			echo "--- avisos de objtool con $kver (primeros 10):"
			grep "warning: objtool:" "$make_log" | head -n 10
			endbr=$(grep -c "warning: objtool:.*ENDBR" "$make_log" || true)
			dato "$kver: $objtool avisos de objtool, $endbr de ellos de ENDBR (IBT)"
		fi
	fi
	if [ "$ok" = 1 ] && [ "$n" -ge 4 ]; then
		pasa "kernel $kver: DKMS compiló e instaló $n módulos en ${segundos} s: $modulos(avisos de objtool: $objtool)"
	elif [ "$ok" = 1 ] && [ "$n" -ge 2 ]; then
		dudosa "kernel $kver: DKMS terminó pero solo hay $n módulos: $modulos"
	else
		[ -n "$make_log" ] && { echo "--- final de make.log con $kver:"; tail -n 60 "$make_log"; }
		falla "kernel $kver: DKMS no compiló (ver dkms-$kver.log y make-$kver.log)"
	fi
	for ko in /usr/lib/modules/"$kver"/kernel/drivers/video/nvidia.ko*; do
		[ -e "$ko" ] && dato "kernel $kver: vermagic de nvidia.ko = $(modinfo -F vermagic "$ko")"
	done
	# El parche del 470 para 6.12 o más nuevo exige modeset=1: con 0,
	# nvidia-drm no registra la tarjeta y Xorg no elige "nvidia" (F0-14).
	# Por archivo: aquí solo están los encabezados, sin modules.dep.
	parm=$(modinfo -F parm "/usr/lib/modules/$kver/kernel/drivers/video/"nvidia-drm.ko* 2>&1)
	case $parm in
		*"1 = enable (default)"*) pasa "kernel $kver: nvidia-drm trae modeset=1 de fábrica" ;;
		*) falla "kernel $kver: nvidia-drm no trae modeset=1: $parm" ;;
	esac
done

# --- 4. ABI de Xorg (F0-10): 470 instalado; 580 descargado sin instalar.
xbps-install -y xorg-server > /tmp/f0-9-xorg.txt 2>&1 \
	&& pasa "F0-10: xorg-server de Void ($(xbps-query -p pkgver xorg-server)) se instala junto al nvidia470 de Pulso" \
	|| { cat /tmp/f0-9-xorg.txt; falla "F0-10: xorg-server no se instala junto a nvidia470 (conflicto de ABI)"; }
bash "$RAIZ/pruebas/fase0/xorg-abi.sh" 470 /usr/lib/xorg/modules "$DIR_PRUEBA" || FALLAS=$((FALLAS + 1))

# El controlador de Xorg (nvidia_drv.so) de la 580 está en nvidia580-libs
# (la plantilla mueve ahí todo usr/lib). Se baja el paquete directo del
# espejo: instalarlo chocaría con la 470.
d580=$(mktemp -d)
p580=$(xbps-query -R -p pkgver nvidia580-libs 2>/dev/null)
dato "nvidia580-libs en Void: ${p580:-no encontrado}"
drv=./usr/lib/xorg/modules/drivers/nvidia_drv.so
if [ -n "$p580" ] && curl -fsSL --retry 3 -o /tmp/nvidia580-libs.xbps "$VOID_ESPEJO/current/nonfree/$p580.x86_64.xbps"; then
	if tar -xf /tmp/nvidia580-libs.xbps -C "$d580" "$drv" && [ -f "$d580/$drv" ]; then
		bash "$RAIZ/pruebas/fase0/xorg-abi.sh" 580 "$d580/usr/lib/xorg/modules" "$DIR_PRUEBA" || FALLAS=$((FALLAS + 1))
	else
		echo "--- archivos de Xorg en $p580:"
		tar -tf /tmp/nvidia580-libs.xbps | grep -i xorg | head -n 20
		dudosa "F0-10: no se pudo sacar nvidia_drv.so de $p580"
	fi
else
	dudosa "F0-10: no se pudo descargar nvidia580-libs para la prueba de ABI"
fi
# Los metadatos de xbps: nvidia470 y nvidia580 declaran conflicts con
# xserver-abi-video mayor que la que admiten.
dato "xorg-server provee: $(xbps-query -p provides xorg-server | tr '\n' ' ')"

terminar_prueba
