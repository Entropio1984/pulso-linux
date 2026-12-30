#!/bin/sh
# La animación usa solo el procesador que sobra: en un equipo de un núcleo
# le sacaba tiempo al arranque. Corre justo después de que dracut abre
# Plymouth (pre-trigger 10).
if [ -s /run/plymouth/pid ]; then
	read -r p < /run/plymouth/pid
	renice -n 19 -p "$p" > /dev/null
fi
