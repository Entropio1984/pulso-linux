#!/bin/bash
# Si el disco del sistema no aparece o no se puede montar, dracut abre una
# consola de emergencia. Con la animación delante no se ve lo que se teclea
# en ella, y explica todo en inglés. Los textos se traducen aquí, al armar
# el initramfs, porque adentro no está lo que lee las traducciones.
check() { return 0; }
depends() { return 0; }
install() {
	local idioma d=/usr/share/pulso/emergencia
	inst_multiple timeout
	mkdir -p "${initdir:?}$d"
	for idioma in es en pt_BR; do
		LC_ALL=$idioma.UTF-8 /usr/libexec/pulso/aviso-emergencia montar @DISCO@ > "$initdir$d/montar.$idioma"
		LC_ALL=$idioma.UTF-8 /usr/libexec/pulso/aviso-emergencia falta > "$initdir$d/falta.$idioma"
	done
	# shellcheck disable=SC2154 # la pone dracut
	inst_hook emergency 99 "$moddir/emergencia.sh"
	# Al disco lo espera un minuto. De fábrica son tres, con la animación
	# andando y sin decir nada.
	mkdir -p "$initdir/etc/cmdline.d"
	echo rd.retry=60 > "$initdir/etc/cmdline.d/50-pulso.conf"
}
