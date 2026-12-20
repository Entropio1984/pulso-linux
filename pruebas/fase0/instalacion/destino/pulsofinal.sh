#!/bin/sh
# Paso final de la prueba (shellprocess@pulsofinal, en el chroot, después
# de bootloader): saved_entry apunta al kernel principal dentro del
# submenú (notas 2.3) y se anota el menú que dejó grub-mkconfig.
set -eu
. /tmp/pulso-prueba/grub.sh
# shellprocess no deja en el registro de Calamares la salida de un comando
# que terminó bien: los datos van también a un archivo que instalar.sh lee
# desde afuera.
: > /var/log/pulso-prueba-final.txt
dato() {
	echo "PULSO-DATO $*"
	echo "$*" >> /var/log/pulso-prueba-final.txt
}

principal=$(kernel_version linux)
respaldo=$(kernel_version linux-lts)
dato "kernel principal: $principal; de respaldo: $respaldo"
grep -E "^[[:space:]]*(menuentry|submenu) " /boot/grub/grub.cfg | sed "s/ --class [^ ]*//g; s/^/   | /"
e=$(grub_entrada "$principal")
[ -n "$e" ] || { echo "No se encontró el kernel $principal en grub.cfg" >&2; exit 1; }
grub-set-default "$e"
dato "saved_entry: $e"
dato "grubenv: $(grub-editenv list | tr '\n' ' ')"
dato "entrada del respaldo: $(grub_entrada "$respaldo")"
mkdir -p /usr/libexec/pulso-prueba
install -m 644 /tmp/pulso-prueba/grub.sh /usr/libexec/pulso-prueba/grub.sh
ls -la /boot /boot/efi/EFI/* 2>&1 | sed 's/^/   | /'
