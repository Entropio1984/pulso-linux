#!/bin/bash
# Postsetup de void-mklive (-x): corta la construcción si el módulo de
# nvidia470 no quedó compilado para el kernel de la live, que si no
# arrancaría sin video y sin decir por qué.
set -euo pipefail
ROOTFS=$1

xbps-query -r "$ROOTFS" -l | awk '$2 ~ /^(linux|nvidia470|xorg-server|lightdm|dkms)/ { print $2 }'
REVISION=$(sed -n 's/^revision=//p' "$(dirname "$0")/../../srcpkgs/nvidia470/template")
case $(xbps-query -r "$ROOTFS" -p pkgver nvidia470) in
	*_"$REVISION") ;;
	*) echo "nvidia470 no es el de Pulso (revision=$REVISION)" >&2; exit 1 ;;
esac
n=0
for vmlinuz in "$ROOTFS"/boot/vmlinuz-*; do
	kver=${vmlinuz##*/vmlinuz-}
	n=$((n + 1))
	for m in nvidia nvidia-modeset nvidia-drm; do
		if ! modinfo -b "$ROOTFS" -k "$kver" -F vermagic "$m"; then
			echo "falta $m para $kver" >&2
			tail -n 60 "$ROOTFS"/var/lib/dkms/nvidia/*/build/make.log >&2 || true
			exit 1
		fi
	done
	# Con modeset=0 y Linux 6.12 o más nuevo, nvidia-drm no registra la
	# tarjeta y Xorg no elige "nvidia" (F0-14, 29-12-2026).
	if ! modinfo -b "$ROOTFS" -k "$kver" -F parm nvidia-drm | grep -F '1 = enable (default)'; then
		echo "nvidia-drm para $kver no trae modeset=1 de fábrica (parche 21)" >&2
		exit 1
	fi
done
[ "$n" -eq 1 ] || { echo "se esperaba un solo kernel y hay $n" >&2; exit 1; }
