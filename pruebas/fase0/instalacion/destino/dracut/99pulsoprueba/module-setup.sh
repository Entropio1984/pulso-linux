#!/bin/bash
# Módulo de dracut solo para la CI de la fase 0: deja marcas en la consola
# serie mientras corre el initramfs (cuándo empieza, cuándo encontró y
# montó la raíz) y, si algo se traba, cada 20 s la lista de procesos con
# dónde espera cada uno en el kernel (wchan). Lo lee qemu-instalado.py.
# En una instalación de verdad no existe.

check() {
	# Solo si se pide con add_dracutmodules.
	return 255
}

depends() {
	return 0
}

# moddir lo define dracut al leer el módulo.
# shellcheck disable=SC2154
install() {
	inst_multiple tr ls sleep
	inst_hook pre-trigger 01 "$moddir/vigilante.sh"
	inst_hook pre-mount 99 "$moddir/marca-raiz.sh"
	inst_hook pre-pivot 99 "$moddir/marca-pivote.sh"
}
