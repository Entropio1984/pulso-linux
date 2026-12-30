#!/bin/bash
# Con pulso.video=seguro, el initramfs tampoco carga controladores de
# video. Lo demás se decide en la etapa 1 (/usr/libexec/pulso/video).
check() { return 0; }
depends() { return 0; }
install() {
	inst_simple /usr/share/pulso/video/sin-controladores.conf
	# shellcheck disable=SC2154 # la pone dracut
	inst_hook pre-udev 10 "$moddir/pulso-video.sh"
}
