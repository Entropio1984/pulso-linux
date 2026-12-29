# Saca de isolinux.cfg.in las mismas entradas en formato de GRUB, para que
# el menú de UEFI (y el "modo grub2" de Ventoy en BIOS) sea el mismo.
# gfxpayload: sin él el kernel hereda la resolución del menú, y con "auto"
# GRUB la pregunta por la BIOS de la tarjeta; por HDMI la GT 740 no
# contesta y queda en 640x480.
#
# Uso: awk -v mapa=la-latin1 -v idioma=es_ES.UTF-8 -v extra="..." -f menu-grub.awk isolinux.cfg.in
/^LABEL / { id = $2 }
/^MENU LABEL / {
	titulo = substr($0, 12)
	gsub(/\^| \(@@KERNVER@@\)/, "", titulo)
}
/^APPEND / {
	linea = substr($0, 8)
	sub(/initrd=[^ ]+ /, "", linea)
	sub(/@@KEYMAP@@/, mapa, linea)
	sub(/@@LOCALE@@/, idioma, linea)
	sub(/@@BOOT_CMDLINE@@/, extra, linea)
	if (linea ~ /@@/) {
		print "menu-grub.awk: marca sin reemplazar en " id > "/dev/stderr"
		exit 1
	}
	printf "menuentry \"%s\" --id %s {\n", titulo, id
	print "\tset gfxpayload=1280x1024x32,1024x768x32,auto"
	printf "\tlinux (${voidlive})/boot/vmlinuz %s\n", linea
	print "\tinitrd (${voidlive})/boot/initrd"
	print "}"
}
