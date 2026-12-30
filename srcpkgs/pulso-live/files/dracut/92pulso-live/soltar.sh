#!/bin/sh
# Con todo en la memoria, suelta la memoria USB para que se pueda sacar, y el
# disco donde esté guardada la ISO, para que se pueda instalar en él.
if [ -e /run/initramfs/squashed.img ]; then
	umount /run/initramfs/live
	if [ -d /run/initramfs/isoscan ]; then
		losetup -d "$(losetup -n -l -O NAME,BACK-FILE | sed -n 's|^\([^ ]*\) */run/initramfs/isoscan/.*|\1|p')"
		umount /run/initramfs/isoscan
	fi
fi
