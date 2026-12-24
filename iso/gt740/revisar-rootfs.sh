#!/bin/bash
# Postsetup de void-mklive (-x): corta la construcción si el módulo de
# nvidia470 no quedó compilado para el kernel de la live, que si no
# arrancaría sin video y sin decir por qué.
set -euo pipefail
ROOTFS=$1

xbps-query -r "$ROOTFS" -l | awk '$2 ~ /^(linux|nvidia470|xorg-server|lightdm|dkms)/ { print $2 }'
case $(xbps-query -r "$ROOTFS" -p pkgver nvidia470) in
	*_100) ;;
	*) echo "nvidia470 no es el de Pulso (revision=100)" >&2; exit 1 ;;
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
done
[ "$n" -eq 1 ] || { echo "se esperaba un solo kernel y hay $n" >&2; exit 1; }
