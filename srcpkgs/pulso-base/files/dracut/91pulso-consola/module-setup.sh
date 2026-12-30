#!/bin/bash
# Lo que dice la consola cuando no está la animación. Si el disco del sistema
# no aparece o no se puede montar, dracut abre una consola de emergencia:
# con la animación delante no se ve lo que se teclea en ella, y explica todo
# en inglés. Los textos se traducen aquí, al armar el initramfs, porque
# adentro no está lo que lee las traducciones.
check() { return 0; }
depends() { return 0; }
install() {
	local idioma texto d=/usr/share/pulso/emergencia
	inst_multiple timeout sed
	mkdir -p "${initdir:?}$d"
	for idioma in es en pt_BR; do
		for texto in "montar @DISCO@" falta arranque clave; do
			# shellcheck disable=SC2086 # una o dos palabras
			LC_ALL=$idioma.UTF-8 /usr/libexec/pulso/aviso-emergencia $texto > "$initdir$d/${texto%% *}.$idioma"
		done
	done
	# shellcheck disable=SC2154 # la pone dracut
	inst_script "$moddir/texto.sh" /usr/libexec/pulso-texto
	inst_hook emergency 99 "$moddir/emergencia.sh"
	# En los dos ganchos: si el disco aparece enseguida, el primero no corre.
	inst_hook initqueue/settled 10 "$moddir/sin-animacion.sh"
	inst_hook pre-mount 10 "$moddir/sin-animacion.sh"
	# Al disco lo espera un minuto. De fábrica son tres, con la animación
	# andando y sin decir nada.
	mkdir -p "$initdir/etc/cmdline.d"
	echo rd.retry=60 > "$initdir/etc/cmdline.d/50-pulso.conf"
}
