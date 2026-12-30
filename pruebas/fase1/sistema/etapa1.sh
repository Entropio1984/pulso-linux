# shellcheck shell=sh
# Prepara lo que falla en algunos casos de F1-4 (pulso.prueba=... en la
# línea del kernel). imagen.sh lo pone en core-services como 00-prueba.sh,
# que corre antes que lo de Void y lo de Pulso: la etapa 1 todavía no tocó
# los discos. QEMU descarta los cambios al terminar.
_caso=$(tr ' ' '\n' < /proc/cmdline | sed -n 's/^pulso.prueba=//p')
mount -o remount,rw /
case $_caso in
	sin-escritorio)
		# Un controlador que no existe: Xorg se cae cada vez que lo intentan.
		printf 'Section "Device"\n\tIdentifier "roto"\n\tDriver "noexiste"\nEndSection\n' > /etc/X11/xorg.conf ;;
	clave)
		# Otro disco cifrado, además del que tiene el sistema.
		echo 'datos LABEL=pulso-datos none luks' > /etc/crypttab ;;
	emergencia)
		# Un disco que no aparece: no se puede revisar.
		echo 'LABEL=perdido /mnt ext4 noauto 0 2' >> /etc/fstab ;;
esac
mount -o remount,ro /
case $_caso in
	clave|emergencia) /usr/libexec/pulso-prueba/agente.sh etapa1 > /dev/null 2>&1 & ;;
	# Lo que se veía en el initramfs, para que lo lea el agente.
	sin-controlador) cat /dev/vcsu1 > /run/consola-de-antes ;;
	grafica-lenta)
		# modprobe.blacklist la frena en el initramfs y en udev. Aparece cinco
		# segundos después de que arrancan los servicios.
		(until pgrep -x runsvdir; do sleep 0.2; done; sleep 5; modprobe bochs) > /dev/null 2>&1 & ;;
esac
