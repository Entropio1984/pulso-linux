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

# xbps-src usa el paquete que compiló Void solo si tiene la misma versión
# que la plantilla. Si Void ya publicó otra, compila la dependencia desde la
# fuente, y lo de Pulso sale enlazado con algo que nadie más tiene (pasó con
# kpmcore el 30-12-2026). Por eso las plantillas de Void toman acá la
# versión que está publicada hoy, sea más nueva o más vieja.
xbps-checkvers -D "$VP" -s -f '%t %r %s' > "$REGISTROS/versiones.txt"
while read -r n publicada plantilla; do
	if [ "$publicada" = "?" ] || [ "$publicada" = "$plantilla" ] || [ -d "$RAIZ/srcpkgs/$n" ]; then
		continue
	fi
	sed -i -e "0,/^version=/s|^version=.*|version=${publicada%_*}|" \
		-e "0,/^revision=/s|^revision=.*|revision=${publicada##*_}|" "$VP/srcpkgs/$n/template"
	echo "$n: la plantilla decía $plantilla y Void publica $publicada"
done < "$REGISTROS/versiones.txt" > "$REGISTROS/plantillas-al-dia.txt"
echo "::group::Plantillas puestas en la versión que Void publica hoy: $(wc -l < "$REGISTROS/plantillas-al-dia.txt")"
cat "$REGISTROS/plantillas-al-dia.txt"
echo "::endgroup::"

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
		estado=1
	fi
done

echo "Paquetes generados:"
find "$VP/hostdir/binpkgs" -name '*.xbps' -printf '%P\t%s\n' | sort | tee "$SALIDA/binpkgs.txt"
exit "$estado"
