#!/bin/sh
# Lo lee el init de dracut con "." (no puede usar exit). Solo en la CI.
read -r _pulso_t _ < /proc/uptime
echo "PULSO-PRUEBA DIAG initramfs t=$_pulso_t montó la raíz y pasa a runit (pre-pivot)" > /dev/ttyS0 2> /dev/null
