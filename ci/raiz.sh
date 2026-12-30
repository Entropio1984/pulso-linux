# shellcheck shell=bash
# Instala un Void con los paquetes de Pulso en una carpeta. Lo incluyen
# iso/construir.sh y pruebas/fase1/sistema/imagen.sh, para que la ISO y la
# prueba salgan del mismo camino. Corre como root en el contenedor de Void;
# quien lo incluye define RAIZ, la carpeta del repositorio de git.

# Monta en DESTINO lo que necesita un chroot y junta en $CONF los
# repositorios del contenedor, uno con los .xbps de CARPETA (en cualquier
# subcarpeta) y el recorte de Pulso, que así vale desde el primer paquete.
raiz_preparar() { # DESTINO CARPETA
	local repo
	# mktemp deja la carpeta solo para root, y es la raíz de lo que se
	# instala: con esos permisos, ninguna cuenta puede abrir nada.
	chmod 755 "$1"
	mkdir -p "$1"/{dev,proc,sys,run} "$1/var/db/xbps/keys"
	mount --rbind --make-rslave /dev "$1/dev"
	mount -t proc proc "$1/proc"
	mount --rbind --make-rslave /sys "$1/sys"
	cp /var/db/xbps/keys/* "$1/var/db/xbps/keys/"

	repo=$(mktemp -d)
	CONF=$(mktemp -d)
	find "$2" -name 'pulso-*.xbps' -exec cp -n {} "$repo/" \;
	xbps-rindex -a "$repo"/*.xbps > /dev/null
	# Solo los repositorios: la imagen de Void trae además un recorte suyo,
	# que saca de Python el archivo que impide a pip pisar los paquetes.
	cp /etc/xbps.d/*-repository-*.conf \
		"$RAIZ/srcpkgs/pulso-base/files/xbps.d/10-pulso-trim.conf" "$CONF/"
	echo "repository=$repo" > "$CONF/0-corrida.conf"
}

raiz_instalar() { # DESTINO PAQUETE ...
	local inicio
	inicio=$(date +%s)
	echo "::group::Instalar el sistema"
	sh "$RAIZ/ci/xbps-install-reintento.sh" -Sy -r "$1" -C "$CONF" -c /var/cache/xbps "${@:2}" < /dev/null
	echo "::endgroup::"
	echo "$(xbps-query -r "$1" -l | wc -l) paquetes en $(($(date +%s) - inicio)) s"
	if xbps-query -r "$1" -l | grep -v '^ii'; then
		echo "Hay paquetes sin configurar" >&2
		return 1
	fi
}

# Lo que haría falta bajar para agregar PAQUETE ..., sin instalarlo:
# "nombre-versión acción arquitectura repositorio instalado comprimido".
raiz_costo() { # DESTINO PAQUETE ...
	xbps-install -n -r "$1" -C "$CONF" "${@:2}" < /dev/null
}

raiz_desmontar() { # DESTINO
	umount -R "$1/dev" "$1/proc" "$1/sys" 2> /dev/null || umount -Rl "$1/dev" "$1/proc" "$1/sys"
}
