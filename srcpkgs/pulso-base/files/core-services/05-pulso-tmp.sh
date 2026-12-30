# shellcheck shell=sh
# Void no vacía nunca /tmp, que está en el disco. Lo que haya ahí es de un
# arranque anterior y no le sirve a nadie. Si alguien montó algo adentro,
# no se toca.
if [ -z "$IS_CONTAINER" ] && ! grep -q ' /tmp/' /proc/self/mountinfo; then
	find /tmp -xdev -mindepth 1 -delete
fi
