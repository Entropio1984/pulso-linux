# Los ajustes de Pulso para los escritorios van antes que los de /etc/xdg.
case ":${XDG_CONFIG_DIRS:=/etc/xdg}:" in
	*:/etc/xdg/pulso:*) ;;
	*) XDG_CONFIG_DIRS=/etc/xdg/pulso:$XDG_CONFIG_DIRS ;;
esac
export XDG_CONFIG_DIRS
