#!/bin/bash
# Compila plantillas de srcpkgs/ con xbps-src sobre un void-packages
# limpio, igual que la CI de Void: usuario sin privilegios ("builder") y
# chroot con xbps-uchroot. Corre como root dentro del contenedor de Void
# (ci/en-void.sh) y deja los paquetes en salida/void-packages/hostdir.
#
# Requiere el contenedor ya preparado:
#   sh ci/preparar-void.sh bash git sudo curl
#
# Uso: bash ci/xbps-src.sh paquete [paquete ...]
set -euo pipefail

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../config.env
. "$RAIZ/config.env"
# La prueba semanal compila con una revisión más nueva que la fijada.
VOID_PACKAGES_REV=${PULSO_VOID_PACKAGES_REV:-$VOID_PACKAGES_REV}

SALIDA=$RAIZ/salida
VP=$SALIDA/void-packages
REGISTROS=$SALIDA/registros
mkdir -p "$SALIDA" "$REGISTROS"

[ $# -gt 0 ] || { echo "uso: $0 paquete [paquete ...]" >&2; exit 2; }

id builder >/dev/null 2>&1 || useradd -G xbuilder -M builder

# void-packages: solo la revisión pedida, sin historia.
if [ ! -d "$VP/.git" ]; then
	# La carpeta puede venir de la caché de la CI, con otro dueño, y git no
	# trabaja en una ajena.
	mkdir -p "$VP"
	chown "$(id -u):$(id -g)" "$VP"
	git init -q "$VP"
	git -C "$VP" remote add origin https://github.com/void-linux/void-packages
	git -C "$VP" fetch -q --depth 1 origin "$VOID_PACKAGES_REV"
	git -C "$VP" checkout -q FETCH_HEAD
fi
git -C "$VP" rev-parse HEAD > "$SALIDA/void-packages.rev"
echo "void-packages en $(cat "$SALIDA/void-packages.rev")"

# Las plantillas de Pulso reemplazan a las de Void con el mismo nombre.
for d in "$RAIZ"/srcpkgs/*; do
	n=${d##*/}
	rm -rf "${VP:?}/srcpkgs/$n"
	cp -a "$d" "$VP/srcpkgs/$n"
done

# Las dependencias salen compiladas del repositorio de Void de hoy.
bash "$RAIZ/ci/void-al-dia.sh" "$VP" "$VOID_ESPEJO/current/bootstrap" "$VOID_ESPEJO/current/nonfree"

# Espejo y forma de chroot, como common/travis/{set_mirror,prepare}.sh.
sed -i "s|https://repo-default.voidlinux.org|$VOID_ESPEJO|g" "$VP"/etc/xbps.d/*.conf
if ! grep -q '^XBPS_CHROOT_CMD=' "$VP/etc/conf" 2>/dev/null; then
	{
		echo "XBPS_CHROOT_CMD=uchroot"
		echo "XBPS_MAKEJOBS=$(nproc)"
	} >> "$VP/etc/conf"
fi

# La fuente de Calamares se verifica contra la sha512 de Lázaro.
for p in "$@"; do
	if [ "$p" = pulso-calamares ]; then
		bash "$RAIZ/ci/verificar-calamares.sh" "$VP"
	fi
done

chown -R builder:builder "$VP"
cd "$VP"
if [ ! -d masterdir-x86_64 ] && [ ! -d masterdir ]; then
	sudo -Eu builder ./xbps-src binary-bootstrap 2>&1 | tee "$REGISTROS/binary-bootstrap.log"
fi

# Un parche que no entra: qué quería cambiar, y qué hay ahí en la versión que
# se está compilando.
mostrar_rechazos() {
	find "$VP"/masterdir*/builddir -name '*.rej' | while read -r r; do
		echo "::group::No entró un cambio en ${r##*/builddir/}"
		cat "$r"
		echo "--- lo que hay ahí:"
		sed -n 's/^@@ -\([0-9]*\).*/\1/p' "$r" | while read -r n; do
			awk -v n="$n" 'FNR > n - 30 && FNR < n + 45 { print FNR ": " $0 }' "${r%.rej}"
		done
		echo "::endgroup::"
	done
}

estado=0
for p in "$@"; do
	echo "::group::xbps-src pkg $p"
	# -1: si aun así falta una dependencia, falla enseguida, no la compila.
	if sudo -Eu builder ./xbps-src -1 -j"$(nproc)" pkg "$p" 2>&1 | tee "$REGISTROS/xbps-src-$p.log"; then
		echo "::endgroup::"
		echo "OK: $p"
	else
		echo "::endgroup::"
		echo "::error title=xbps-src::No se pudo compilar $p (ver salida/registros/xbps-src-$p.log)"
		mostrar_rechazos
		estado=1
	fi
done

echo "Paquetes generados:"
find "$VP/hostdir/binpkgs" -name '*.xbps' -printf '%P\t%s\n' | sort | tee "$SALIDA/binpkgs.txt"
exit "$estado"
