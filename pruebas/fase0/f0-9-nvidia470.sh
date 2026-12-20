#!/bin/bash
# F0-9 y F0-10: el nvidia470 de Pulso (revision=100, parches de Lázaro)
# reemplaza al de Void, incluido -libs-32bit, gracias a 00-pulso.conf;
# su módulo compila con DKMS para cada kernel de NVIDIA470_KERNELS; y los
# controladores 470 y 580 pasan el control de ABI del Xorg de Void.
#
# Corre como root en un contenedor de Void recién preparado con
#   sh ci/preparar-void.sh bash curl zstd void-repo-nonfree \
#      void-repo-multilib void-repo-multilib-nonfree
# y con los paquetes ya compilados en salida/void-packages/hostdir.
set -uo pipefail
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=comun.sh
. "$RAIZ/pruebas/fase0/comun.sh"
iniciar_prueba f0-9

BIN=$RAIZ/salida/void-packages/hostdir/binpkgs
NV=470.256.02
PAQS="nvidia470 nvidia470-libs nvidia470-gtklibs nvidia470-dkms nvidia470-opencl nvidia470-libs-32bit"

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

# --- 1. Instalación nueva: con 00-pulso.conf, xbps elige el de Pulso.
pulso_activo
xbps-query -L
plan=$(xbps-install -n nvidia470 nvidia470-libs-32bit)
echo "$plan"
malos=$(echo "$plan" | awk '$1 ~ /^nvidia470/ && ($1 !~ /_100$/ || $4 !~ /binpkgs/)')
cuantos=$(echo "$plan" | awk '$1 ~ /^nvidia470/' | wc -l)
if [ "$cuantos" -ge 6 ] && [ -z "$malos" ]; then
	pasa "instalación nueva: los $cuantos paquetes nvidia470* salen del repositorio de Pulso con revision=100"
else
	falla "instalación nueva: $cuantos paquetes nvidia470*; fuera de lo esperado: ${malos:-ninguno}"
fi

# --- 2. Equipo que ya tenía el de Void: al activar Pulso, -Su lo reemplaza.
pulso_inactivo
dato "nvidia470 en Void: $(version_elegida nvidia470)"
if xbps-install -y nvidia470 nvidia470-libs-32bit > /tmp/f0-9-void.txt 2>&1; then
	echo "--- instalado desde Void:"; versiones_instaladas
else
	cat /tmp/f0-9-void.txt
	falla "no se pudo instalar el nvidia470 de Void (punto de partida de la prueba)"
fi
pulso_activo
xbps-install -nu
if xbps-install -yu > /tmp/f0-9-cambio.txt 2>&1; then
	cat /tmp/f0-9-cambio.txt
	echo "--- después de activar 00-pulso.conf y actualizar:"; versiones_instaladas | tee /tmp/f0-9-vers.txt
	if ! grep -v "_100$" /tmp/f0-9-vers.txt | grep . >/dev/null; then
		pasa "reemplazo: xbps-install -u cambió los 6 paquetes de Void por los de Pulso (incluido -libs-32bit), sin choques"
	else
		falla "reemplazo: quedaron paquetes sin revision=100: $(grep -v '_100$' /tmp/f0-9-vers.txt | tr '\n' ' ')"
	fi
else
	cat /tmp/f0-9-cambio.txt
	falla "reemplazo: xbps-install -u falló al cambiar al nvidia470 de Pulso"
fi
[ -e /usr/lib32/libGLX_nvidia.so.0 ] && pasa "-libs-32bit: /usr/lib32/libGLX_nvidia.so.0 instalado" \
	|| falla "-libs-32bit: falta /usr/lib32/libGLX_nvidia.so.0"

# --- 3. DKMS contra cada kernel (solo hacen falta los encabezados).
cabeceras=""
for k in $NVIDIA470_KERNELS; do cabeceras="$cabeceras $k-headers"; done
# shellcheck disable=SC2086
xbps-install -y $cabeceras > /tmp/f0-9-cabeceras.txt 2>&1 || { cat /tmp/f0-9-cabeceras.txt; falla "no se pudieron instalar$cabeceras"; }
for k in $NVIDIA470_KERNELS; do
	kver=$(xbps-query -p pkgver "$k-headers" 2>/dev/null | sed "s/^$k-headers-//")
	[ -n "$kver" ] || { falla "$k: sin encabezados instalados"; continue; }
	echo "::group::DKMS nvidia $NV para $kver"
	registro=$DIR_PRUEBA/dkms-$kver.log
	inicio=$(date +%s)
	if dkms build -m nvidia -v "$NV" -k "$kver" > "$registro" 2>&1 &&
	   dkms install --force -m nvidia -v "$NV" -k "$kver" >> "$registro" 2>&1; then
		ok=1
	else
		ok=0
	fi
	segundos=$(( $(date +%s) - inicio ))
	# dkms deja make.log en build/ (falla) o en <kver>/x86_64/log (éxito).
	for m in /var/lib/dkms/nvidia/$NV/build/make.log /var/lib/dkms/nvidia/$NV/$kver/x86_64/log/make.log; do
		[ -f "$m" ] && cp "$m" "$DIR_PRUEBA/make-$kver.log"
	done
	tail -n 40 "$registro"
	echo "::endgroup::"
	modulos=$(find "/usr/lib/modules/$kver" -name 'nvidia*.ko*' -printf '%f ' 2>/dev/null)
	n=$(echo "$modulos" | wc -w)
	objtool=$(grep -c "objtool" "$DIR_PRUEBA/make-$kver.log" 2>/dev/null || true)
	if [ "$ok" = 1 ] && [ "$n" -ge 4 ]; then
		pasa "$k ($kver): DKMS compiló e instaló $n módulos en ${segundos} s: $modulos(avisos de objtool: ${objtool:-0})"
	elif [ "$ok" = 1 ] && [ "$n" -ge 2 ]; then
		dudosa "$k ($kver): DKMS terminó pero solo hay $n módulos: $modulos"
	else
		falla "$k ($kver): DKMS no compiló (ver dkms-$kver.log y make-$kver.log en los artefactos)"
	fi
	for ko in /usr/lib/modules/"$kver"/kernel/drivers/video/nvidia.ko*; do
		[ -e "$ko" ] && dato "$k: vermagic de nvidia.ko = $(modinfo -F vermagic "$ko")"
	done
done

# --- 4. ABI de Xorg (F0-10): 470 instalado; 580 descargado sin instalar.
xbps-install -y xorg-server > /tmp/f0-9-xorg.txt 2>&1 \
	&& pasa "F0-10: xorg-server de Void ($(xbps-query -p pkgver xorg-server)) se instala junto al nvidia470 de Pulso" \
	|| { cat /tmp/f0-9-xorg.txt; falla "F0-10: xorg-server no se instala junto a nvidia470 (conflicto de ABI)"; }
bash "$RAIZ/pruebas/fase0/xorg-abi.sh" 470 /usr/lib/xorg/modules "$DIR_PRUEBA" || FALLAS=$((FALLAS + 1))

d580=$(mktemp -d)
p580=$(xbps-query -R -p pkgver nvidia580 2>/dev/null)
dato "nvidia580 en Void: ${p580:-no encontrado}"
# Se baja el paquete directo del espejo: instalarlo chocaría con la 470.
if [ -n "$p580" ] && curl -fsSL -o /tmp/nvidia580.xbps "$VOID_ESPEJO/current/nonfree/$p580.x86_64.xbps"; then
	tar -xf /tmp/nvidia580.xbps -C "$d580" ./usr/lib/xorg/modules/drivers/nvidia_drv.so 2>/dev/null
	if [ -f "$d580/usr/lib/xorg/modules/drivers/nvidia_drv.so" ]; then
		bash "$RAIZ/pruebas/fase0/xorg-abi.sh" 580 "$d580/usr/lib/xorg/modules" "$DIR_PRUEBA" || FALLAS=$((FALLAS + 1))
	else
		dudosa "F0-10: no se pudo sacar nvidia_drv.so de $p580"
	fi
else
	dudosa "F0-10: no se pudo descargar nvidia580 para la prueba de ABI"
fi
# Los metadatos de xbps: nvidia470 y nvidia580 declaran conflicts con
# xserver-abi-video mayor que la que admiten.
dato "xorg-server provee: $(xbps-query -p provides xorg-server | tr '\n' ' ')"

terminar_prueba
