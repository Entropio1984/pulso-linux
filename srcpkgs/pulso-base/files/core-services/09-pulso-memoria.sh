# shellcheck shell=sh
# Después de 08-sysctl.sh.
if [ -z "$IS_CONTAINER" ]; then
	/usr/libexec/pulso/memoria
fi
