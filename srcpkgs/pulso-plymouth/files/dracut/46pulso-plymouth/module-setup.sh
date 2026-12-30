#!/bin/bash
# El programa y el tema los pone el módulo de Plymouth. Este le baja la
# prioridad apenas empieza.
check() { return 0; }
depends() { echo plymouth; }
install() {
	inst_multiple renice
	# shellcheck disable=SC2154 # la pone dracut
	inst_hook pre-trigger 11 "$moddir/prioridad.sh"
}
