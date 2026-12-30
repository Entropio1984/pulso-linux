#!/bin/bash
# El initramfs de la ISO: el idioma elegido en el menú, la copia a la memoria
# y qué hacer si no aparece la memoria USB. Entra solo si se lo nombra
# (iso/construir.sh): al de un equipo instalado no le sirve.
check() { return 255; }
depends() { echo dmsquash-live plymouth pulso-plymouth pulso-video pulso-consola; }
install() {
	local idioma d=/usr/share/pulso/emergencia
	inst_multiple umount losetup stat sed sleep
	# Antes que parse-dmsquash-live.sh, que va en el 30.
	# shellcheck disable=SC2154 # la pone dracut
	inst_hook cmdline 20 "$moddir/preparar.sh"
	inst_script "$moddir/avance.sh" /usr/libexec/pulso-avance
	inst_hook pre-pivot 30 "$moddir/soltar.sh"
	# El primero reemplaza lo que dice 91pulso-consola de un disco.
	mkdir -p "${initdir:?}$d"
	for idioma in es en pt_BR; do
		LC_ALL=$idioma.UTF-8 /usr/libexec/pulso-live/textos-arranque falta > "$initdir$d/falta.$idioma"
		LC_ALL=$idioma.UTF-8 /usr/libexec/pulso-live/textos-arranque copia > "$initdir$d/copia.$idioma"
	done
}
