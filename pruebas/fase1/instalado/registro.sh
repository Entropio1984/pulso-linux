#!/bin/sh
# Lo que anotó el instalador, si algo salió mal. Lo abre f1-10-qemu.py en la
# live, como a los agentes.
{
	echo INICIO
	free -m
	lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT
	df -h
	dmesg | tail -n 15
	grep -v 'Next slide' /root/.cache/calamares/session.log | tail -n 150 | cut -c 1-400
	echo FIN
} > /dev/ttyS0 2>&1
