# Los ajustes de Pulso para los escritorios van antes que los de /etc/xdg.
case ":${XDG_CONFIG_DIRS:=/etc/xdg}:" in
	*:/etc/xdg/pulso:*) ;;
	*) XDG_CONFIG_DIRS=/etc/xdg/pulso:$XDG_CONFIG_DIRS ;;
esac
# Lo mismo con los datos. Esa carpeta trae un enlace a las traducciones del
# sistema: xdg-user-dirs 0.20 las busca en la primera de la lista que tenga
# una "locale". En Void era /usr/local/share, que la tiene vacía, y las
# carpetas personales quedaban en inglés (Downloads y no Descargas).
case ":${XDG_DATA_DIRS:=/usr/local/share:/usr/share}:" in
	*:/usr/share/pulso/xdg:*) ;;
	*) XDG_DATA_DIRS=/usr/share/pulso/xdg:$XDG_DATA_DIRS ;;
esac
export XDG_CONFIG_DIRS XDG_DATA_DIRS
