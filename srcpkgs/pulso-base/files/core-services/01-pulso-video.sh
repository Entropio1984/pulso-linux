# shellcheck shell=sh
# Va antes de 02-udev.sh, que carga los controladores de video. La etapa 1
# lee este archivo con ".": no puede usar exit, y lo que falle adentro no
# puede frenar el arranque.
if [ -z "$IS_CONTAINER" ]; then
	msg "Modo de video: $(/usr/libexec/pulso/video)"
fi
