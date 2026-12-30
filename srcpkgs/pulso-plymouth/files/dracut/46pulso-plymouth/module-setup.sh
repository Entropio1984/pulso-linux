#!/bin/bash
# El programa y el tema los pone el módulo de Plymouth, que lo abre en el
# gancho 10. Este le quita antes la espera en el modo gráfico seguro, y
# después le baja la prioridad.
check() { return 0; }
depends() { echo plymouth; }
install() {
	inst_multiple renice sed
	# shellcheck disable=SC2154 # la pone dracut
	inst_hook pre-trigger 09 "$moddir/sin-espera.sh"
	inst_hook pre-trigger 11 "$moddir/prioridad.sh"
}
