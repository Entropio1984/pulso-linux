# shellcheck shell=sh
# Candado de los motores de Pulso (notas 2.1, plan rev. 3). Prototipo de
# la fase 0: lo usa la prueba F0-7. Se carga con ".".
#
# El candado lo toma siempre un motor que ya corre como root: pkexec
# cierra los descriptores desde el 3, así que no puede venir de la
# ventana. El motor lo deja en el descriptor 9 y sus hijos lo heredan;
# un hijo que ya lo tiene no lo vuelve a pedir (si abriera el archivo y
# llamara a flock, se trabaría contra su propio padre).
#
# tomar_candado [SEGUNDOS]   espera hasta SEGUNDOS (600) y vuelve con 1
#                            si no lo consigue.

CANDADO=${CANDADO:-/run/pulso-pkg.lock}

candado_heredado() {
	[ -e /proc/self/fd/9 ] || return 1
	[ -e "$CANDADO" ] || return 1
	[ "$(stat -L -c %d:%i /proc/self/fd/9 2>/dev/null)" = "$(stat -c %d:%i "$CANDADO")" ]
}

tomar_candado() {
	candado_heredado && return 0
	exec 9>> "$CANDADO"
	flock -w "${1:-600}" 9
}
