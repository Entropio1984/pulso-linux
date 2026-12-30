# shellcheck shell=sh
# Los ajustes del sistema en vivo van antes que los de Pulso.
case ":$XDG_CONFIG_DIRS:" in
	*:/etc/xdg/pulso-live:*) ;;
	*) XDG_CONFIG_DIRS=/etc/xdg/pulso-live:$XDG_CONFIG_DIRS ;;
esac
export XDG_CONFIG_DIRS
