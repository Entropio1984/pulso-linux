# shellcheck shell=sh
# Cierra la pantalla de arranque antes de que LightDM abra Xorg: en Void
# no lo hace nadie más. La última imagen queda en pantalla.
if command -v plymouth > /dev/null && plymouth --ping 2> /dev/null; then
	plymouth quit --retain-splash
fi
