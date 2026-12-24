#!/bin/sh
# Prototipo de pulso-install --post-copia (fase 0), la parte que corre
# DENTRO del chroot del destino (plan, 2.3). La red ya la puso
# post-copia-anfitrion.sh, que también la devuelve al terminar.
#
# Sigue el orden del plan con lo que la fase 0 necesita probar:
#  1. repositorios          2. restos de la live, machine-id, idioma,
#  3. pulso-base (dracut,      teclado y reloj al estilo de Void
#     Plymouth)             4. xbps-reconfigure -fa, una sola vez
#  5. /etc/default/grub     6. un módulo DKMS (barra de avance, F0-5;
#  9. initramfs de cada        ganchos, F0-6)
#     kernel con dracut     10. solo en la CI: el agente que revisa los
#                               arranques en QEMU
# Los pasos 7 y 8 (escritorios y lo que depende del equipo) no hacen
# falta: la live ya trae XFCE.
#
# Escribe líneas "PULSO-PROGRESO N texto" que pulsoextras convierte en la
# barra de Calamares, y líneas "PULSO-DATO clave: valor" que instalar.sh
# junta para el informe.
#
# Uso (en el chroot): sh /tmp/pulso-prueba/post-copia.sh IDIOMA TECLADO
set -eu
IDIOMA=$1
TECLADO=$2
P=/tmp/pulso-prueba

progreso() { echo "PULSO-PROGRESO $1 $2"; }
dato() { echo "PULSO-DATO $*"; }
paso() { echo "== $*"; }

# Corre un comando largo y, mientras tanto, cada 2 segundos avisa a la
# barra: avanza de DESDE hacia HASTA sin llegar, y el texto lleva el
# tiempo que va. Así la barra no se queda quieta en una compilación DKMS
# de varios minutos (notas 1.3).
con_latido() { # DESDE HASTA TEXTO -- COMANDO...
	_desde=$1 _hasta=$2 _texto=$3
	shift 4
	_log=$(mktemp)
	"$@" > "$_log" 2>&1 &
	_pid=$!
	_t=0
	while kill -0 "$_pid" 2>/dev/null; do
		_pct=$((_desde + (_hasta - _desde) * _t / (_t + 30)))
		printf 'PULSO-PROGRESO %d %s (%d:%02d)\n' "$_pct" "$_texto" $((_t / 60)) $((_t % 60))
		sleep 2
		_t=$((_t + 2))
	done
	if wait "$_pid"; then _rc=0; else _rc=$?; fi
	sed 's/^/   | /' "$_log"
	rm -f "$_log"
	dato "segundos $_texto: $_t"
	return "$_rc"
}

# Pone VAR="valor" en /etc/rc.conf (reemplaza la línea, comentada o no).
rc_conf() {
	if grep -qE "^#? *$1=" /etc/rc.conf; then
		sed -i -E "s|^#? *$1=.*|$1=\"$2\"|" /etc/rc.conf
	else
		echo "$1=\"$2\"" >> /etc/rc.conf
	fi
}

kernels() { for _k in /usr/lib/modules/*/; do _k=${_k%/}; echo "${_k##*/}"; done; }

# Instala solo lo que falta (xbps-install con todo ya instalado no hace
# nada útil y su código de salida no es lo que importa acá).
faltantes() { for _p in "$@"; do xbps-query "$_p" >/dev/null 2>&1 || echo "$_p"; done; }

# --- 1. Repositorios ---------------------------------------------------------
progreso 2 "Preparando los repositorios"
paso "1. Repositorios"
# Pulso todavía no tiene repositorio publicado: se usa el espejo de la CI
# (lo que hará pulso-mirrors) para bajar lo que falte.
mkdir -p /etc/xbps.d
cp "$P"/xbps.d/*.conf /etc/xbps.d/
ls /etc/xbps.d
dato "resolv.conf durante la instalación: $(grep -c '^nameserver' /etc/resolv.conf) servidores"
con_latido 2 5 "Preparando los repositorios" -- xbps-install -S

# --- 2. Restos de la live y archivos de Void (#25b, #65) -------------------
progreso 5 "Quitando lo que solo sirve en la live"
paso "2. Restos de la live"
for f in /usr/sbin/void-installer /etc/issue /etc/motd /etc/lightdm/.session \
	/etc/sudoers.d/99-void-live /etc/polkit-1/rules.d/void-live.rules; do
	if [ -e "$f" ]; then rm -f "$f"; dato "quitado de la live: $f"; fi
done
if id anon >/dev/null 2>&1; then
	userdel -r anon
	dato "quitado de la live: usuario anon"
fi
if grep -q -- '-a ' /etc/sv/agetty-tty1/conf 2>/dev/null; then
	sed -i 's/GETTY_ARGS="--noclear -a [^"]*"/GETTY_ARGS="--noclear"/' /etc/sv/agetty-tty1/conf
	dato "quitado de la live: inicio automático en tty1"
fi
for m in /usr/lib/dracut/modules.d/*vmklive* /usr/lib/dracut/modules.d/*autoinstaller*; do
	[ -e "$m" ] && dato "módulo de dracut de la live: ${m##*/}"
done

# machine-id (notas 1.2): borrar primero; --ensure conserva uno válido.
if [ -s /etc/machine-id ]; then dato "machine-id que venía de la live: $(cat /etc/machine-id)"; fi
rm -f /etc/machine-id /var/lib/dbus/machine-id
dbus-uuidgen --ensure=/etc/machine-id
mkdir -p /var/lib/dbus
ln -sf /etc/machine-id /var/lib/dbus/machine-id
dato "machine-id: $(cat /etc/machine-id)"

# Idioma: /etc/default/libc-locales dice qué locales se generan; en, es
# y pt siempre (plan, #14), más el elegido.
progreso 8 "Configurando el idioma"
for l in "$IDIOMA" en_US.UTF-8 es_ES.UTF-8 pt_BR.UTF-8; do
	sed -i -E "s|^#($l UTF-8)|\1|" /etc/default/libc-locales
done
con_latido 8 11 "Configurando el idioma" -- xbps-reconfigure -f glibc-locales
echo "LANG=$IDIOMA" > /etc/locale.conf
dato "locales: $(grep -vE '^#|^$' /etc/default/libc-locales | tr '\n' ' ')"

# Lo que dejaron los módulos de las pantallas de Calamares, que corrieron
# antes (en la CI las pantallas se muestran con los valores de sus .conf
# y instalar.sh aprieta "Siguiente").
dato "Calamares, teclado: vconsole.conf: $(tr '\n' ' ' < /etc/vconsole.conf 2>/dev/null || echo 'no hay'); X11: $(grep -hoE 'Option +"XkbLayout" +"[^"]*"' /etc/X11/xorg.conf.d/00-keyboard.conf 2>/dev/null || echo 'no hay')"
dato "Calamares, zona horaria: $(readlink /etc/localtime 2>/dev/null || echo 'sin /etc/localtime')"

# Teclado de la consola: runit lee /etc/rc.conf; dracut no lo lee, lee
# /etc/vconsole.conf (se comprueba en el paso 9).
rc_conf KEYMAP "$TECLADO"
rc_conf HARDWARECLOCK UTC
printf 'KEYMAP=%s\n' "$TECLADO" > /etc/vconsole.conf
dato "rc.conf: $(grep -E '^(KEYMAP|HARDWARECLOCK)=' /etc/rc.conf | tr '\n' ' ')"

# /etc/fstab en el orden en que se monta. Calamares escribe las líneas en
# el orden de las particiones en el disco (EFI, /boot, raíz) y la etapa 1
# de runit monta con "mount -a", que sigue el orden del archivo: con
# /boot/efi antes que /boot, la carpeta /boot/efi todavía no existe,
# mount -a falla y runit abre una consola de emergencia que Plymouth tapa
# (el equipo se queda en la pantalla de arranque). systemd ordena los
# montajes por su cuenta; runit no. Se ordena por punto de montaje, como
# hace el módulo mount de Calamares al montar: cada carpeta queda después
# de la que la contiene. Los comentarios quedan arriba, en su orden.
puntos_fstab() { awk '!/^[[:space:]]*(#|$)/ { printf "%s%s", s, $2; s = " " }' "$1"; }
if [ -s /etc/fstab ]; then
	antes=$(puntos_fstab /etc/fstab)
	tab=$(printf '\t')
	awk -v OFS="$tab" '/^[[:space:]]*(#|$)/ { print 0, "", $0; next } { print 1, $2, $0 }' /etc/fstab |
		LC_ALL=C sort -s -t "$tab" -k1,1 -k2,2 | cut -f3- > /etc/fstab.pulso-nuevo
	if [ "$(wc -l < /etc/fstab.pulso-nuevo)" -eq "$(wc -l < /etc/fstab)" ]; then
		cat /etc/fstab.pulso-nuevo > /etc/fstab
	else
		dato "fstab: no se ordenó (el resultado no tenía las mismas líneas)"
	fi
	rm -f /etc/fstab.pulso-nuevo
	dato "fstab: orden de Calamares: $antes; orden para mount -a: $(puntos_fstab /etc/fstab)"
fi

# --- 3. pulso-base: dracut y Plymouth ----------------------------------------
progreso 12 "Instalando la pantalla de arranque"
paso "3. Plymouth y dracut"
falta=$(faltantes plymouth)
if [ -n "$falta" ]; then
	con_latido 12 22 "Instalando la pantalla de arranque" -- xbps-install -y $falta
else
	dato "plymouth ya venía en la live"
fi
mkdir -p /usr/share/plymouth/themes
cp -R "$P/plymouth/pulso-prueba" /usr/share/plymouth/themes/
plymouth-set-default-theme pulso-prueba
cat > /etc/plymouth/plymouthd.conf <<'EOF'
# Pulso Linux (prueba de la fase 0)
[Daemon]
Theme=pulso-prueba
# Sin la espera de 5 segundos: en un arranque rápido no se vería nunca.
ShowDelay=0
DeviceTimeout=8
EOF
cat > /etc/dracut.conf.d/10-pulso.conf <<'EOF'
# Pulso Linux: initramfs del equipo (no genérico), comprimido con zstd,
# con la pantalla de arranque.
hostonly="yes"
hostonly_cmdline="no"
compress="zstd"
add_dracutmodules+=" plymouth "
EOF
# Solo en la CI: hostonly mira el equipo donde corre la instalación (el
# runner de GitHub, una máquina de Hyper-V) y el disco arranca después en
# QEMU, con otro video y otro disco. En una instalación de verdad es el
# mismo equipo y esto no hace falta.
cat > /etc/dracut.conf.d/90-prueba-qemu.conf <<'EOF'
add_drivers+=" bochs virtio_gpu virtio_pci virtio_blk "
add_dracutmodules+=" pulsoprueba "
EOF
# También solo en la CI: marcas en la consola serie desde el initramfs y
# desde la etapa 1 de runit, para saber dónde se traba un arranque.
cp -R "$P/dracut/99pulsoprueba" /usr/lib/dracut/modules.d/
chmod 755 /usr/lib/dracut/modules.d/99pulsoprueba/*.sh
install -m 644 "$P/etapa1-diag-inicio.sh" /etc/runit/core-services/00-pulso-prueba-diag.sh
install -m 644 "$P/etapa1-diag-fin.sh" /etc/runit/core-services/98-pulso-prueba-diag.sh
dato "dracut.conf de Void: $(grep -vhE '^#|^$' /etc/dracut.conf /usr/lib/dracut/dracut.conf.d/*.conf 2>/dev/null | tr '\n' ' ')"
# Cierre de Plymouth antes de LightDM (notas 2.5): las dos formas se
# prueban en QEMU; el agente elige cuál en cada arranque.
install -m 644 "$P/99-pulso-plymouth.sh" /etc/runit/core-services/99-pulso-plymouth.sh

# --- 4. xbps-reconfigure -fa, una sola vez ------------------------------------
progreso 24 "Configurando el sistema copiado"
paso "4. xbps-reconfigure -fa"
con_latido 24 50 "Configurando el sistema copiado" -- xbps-reconfigure -fa ||
	dato "F0-2 AVISO: xbps-reconfigure -fa terminó con error (ver arriba)"
if [ -e /boot/grub/grub.cfg ]; then
	dato "F0-6 NO PASA: 50-grub creó /boot/grub/grub.cfg antes de bootloader"
else
	dato "F0-6 PASA: 50-grub no creó grub.cfg durante xbps-reconfigure -fa (no hay /boot/grub todavía)"
fi

# --- 5. Parámetros de arranque (pulso-hwprofile) -------------------------------
progreso 52 "Preparando el menú de arranque"
paso "5. /etc/default/grub"
grub_def() {
	if grep -qE "^#? *$1=" /etc/default/grub; then
		sed -i -E "s|^#? *$1=.*|$1=$2|" /etc/default/grub
	else
		echo "$1=$2" >> /etc/default/grub
	fi
}
grub_def GRUB_DEFAULT saved
grub_def GRUB_TIMEOUT 3
grub_def GRUB_DISTRIBUTOR '"Pulso"'
grub_def GRUB_DISABLE_OS_PROBER true
# Solo en la CI se agrega la consola serie (el agente escribe ahí) y se
# le dice a Plymouth que no la use: la clave de LUKS tiene que entrar por
# el teclado, con el mapa del initramfs.
grub_def GRUB_CMDLINE_LINUX_DEFAULT '"loglevel=4 quiet splash console=ttyS0,115200 console=tty0 plymouth.ignore-serial-consoles"'
# Raíz cifrada: el módulo crypt de dracut (sin systemd) solo pide la clave
# de los dispositivos que nombra rd.luks.uuid (o con rd.auto=1). dracut
# los agrega solo con hostonly_cmdline, que dentro de un chroot queda
# apagado: el initramfs que se hace acá no pedía la clave y la raíz no
# aparecía (corrida 50607633451). Va en GRUB_CMDLINE_LINUX, como lo hace
# el módulo grubcfg de Calamares.
luks=$(awk '!/^[[:space:]]*#/ && NF >= 2 {print $2}' /etc/crypttab 2>/dev/null | sed -n 's/^UUID=//p')
if [ -n "$luks" ]; then
	grub_def GRUB_CMDLINE_LINUX "\"$(for u in $luks; do printf 'rd.luks.uuid=%s ' "$u"; done | sed 's/ $//')\""
	dato "raíz cifrada: $(grep '^GRUB_CMDLINE_LINUX=' /etc/default/grub)"
fi
grep -E '^GRUB_' /etc/default/grub

# --- 6. Controlador con DKMS (un módulo de prueba) -----------------------------
progreso 54 "Preparando el controlador de la tarjeta gráfica"
paso "6. DKMS"
# Void solo guarda la última versión de cada paquete. Si el espejo sacó un
# kernel nuevo después de armarse la ISO, los encabezados que baja son del
# nuevo y no sirven para el de la live ("Your kernel headers ... cannot be
# found", corrida 51463425261: ISO con 6.18.70 y espejo con 6.18.71, a
# minutos de diferencia). Los kernels se ponen primero en la versión del
# espejo, con el mismo índice (el del paso 1) del que salen los encabezados.
series() { xbps-query -l | awk '{print $2}' | sed -nE 's/^(linux[0-9]+\.[0-9]+)-[0-9].*/\1/p' | sort -u; }
viejos=""
for n in linux linux-lts $(series); do
	tiene=$(xbps-query -p pkgver "$n" 2>/dev/null) || continue
	hay=$(xbps-query -R -p pkgver "$n" 2>/dev/null) || continue
	if [ -n "$hay" ] && [ "$tiene" != "$hay" ]; then
		viejos="$viejos $n"
		dato "kernel: la live trae $tiene y el espejo $hay"
	fi
done
if [ -n "$viejos" ]; then
	con_latido 54 57 "Actualizando el kernel" -- xbps-install -yu $viejos
	# Los kernels de Void dejan sus archivos al actualizarse (preserve).
	# vkpurge no borra el que está corriendo, que en una instalación de
	# verdad es el de la live: el que sobra acá. Todavía no hay módulos DKMS
	# ni GRUB, así que alcanza con quitar sus archivos.
	for k in $(kernels); do
		if ! xbps-query -o "/boot/vmlinuz-$k" 2>/dev/null | grep -q .; then
			rm -rf "/usr/lib/modules/$k" "/boot/vmlinuz-$k" "/boot/config-$k" \
				"/boot/System.map-$k" "/boot/initramfs-$k.img"
			dato "kernel anterior quitado: $k"
		fi
	done
else
	dato "kernel: los de la live son los del espejo"
fi
# shellcheck disable=SC2046 # una palabra por paquete
falta=$(faltantes dkms linux-headers linux-lts-headers $(series | sed 's/$/-headers/'))
[ -z "$falta" ] || con_latido 57 60 "Bajando lo necesario para compilar el controlador" -- xbps-install -y $falta
cp -R "$P/dkms/pulso-prueba-1.0" /usr/src/
dkms add pulso-prueba/1.0
avance=60
for k in $(kernels); do
	con_latido "$avance" $((avance + 10)) "Compilando el controlador para el kernel $k" -- \
		dkms install pulso-prueba/1.0 -k "$k"
	avance=$((avance + 10))
done
dkms status
# F0-6: 10-dkms no recompila lo que ya está compilado. Se corre a
# propósito el gancho del kernel (no es parte de la instalación) y se
# mira si el .ko cambió.
for k in $(kernels); do
	ko=$(find "/usr/lib/modules/$k" -name 'pulso_prueba.ko*' | head -n 1)
	[ -n "$ko" ] || { dato "F0-6 NO PASA: no está el módulo de prueba para $k"; continue; }
	antes=$(stat -c %Y "$ko")
	paquete=$(xbps-query -o "/usr/lib/modules/$k/modules.order" 2>/dev/null | sed 's/: .*//; s/-[^-]*$//' | head -n 1)
	[ -n "$paquete" ] || paquete=$(xbps-query -o "/boot/vmlinuz-$k" | sed 's/: .*//; s/-[^-]*$//' | head -n 1)
	con_latido 80 82 "Revisando los ganchos del kernel $k" -- \
		sh -c 'xbps-reconfigure -f "$1" > /tmp/pulso-f06.log 2>&1' f06 "$paquete" || true
	salida=$(cat /tmp/pulso-f06.log 2>/dev/null)
	rm -f /tmp/pulso-f06.log
	despues=$(stat -c %Y "$ko")
	if [ "$antes" = "$despues" ] && ! echo "$salida" | grep -q "Building DKMS module 'pulso-prueba"; then
		dato "F0-6 PASA: xbps-reconfigure -f $paquete no recompiló el módulo DKMS ya compilado"
	else
		dato "F0-6 NO PASA: xbps-reconfigure -f $paquete recompiló el módulo DKMS"
	fi
done
[ -e /boot/grub/grub.cfg ] && dato "F0-6 NO PASA: 50-grub creó grub.cfg en el paso 6" || true

# --- 9. Initramfs de cada kernel, con dracut directo ---------------------------
progreso 82 "Preparando el arranque"
paso "9. initramfs"
# Las pruebas y los lsinitrd de este paso corren con latido, como todo lo
# que tarda: F0-5 mide la --post-copia entera.
# Primero, qué teclado lleva el initramfs si solo está /etc/rc.conf (como
# Void lo lee): se aparta vconsole.conf un momento.
k1=$(kernels | head -n 1)
probar_solo_rcconf() {
	mv /etc/vconsole.conf /etc/vconsole.conf.aparte
	dracut -q --force /tmp/initramfs-solo-rcconf.img "$k1" || true
	mv /etc/vconsole.conf.aparte /etc/vconsole.conf
	mapa=$(lsinitrd /tmp/initramfs-solo-rcconf.img 2>/dev/null | grep -oE 'keymaps/[^ ]+\.map(\.gz)?' | head -n 3 | tr '\n' ' ')
	cfg=$(lsinitrd -f etc/vconsole.conf /tmp/initramfs-solo-rcconf.img 2>/dev/null | tr '\n' ' ')
	dato "teclado del initramfs solo con rc.conf: ${mapa:-ninguno}; vconsole.conf adentro: ${cfg:-no hay}"
	rm -f /tmp/initramfs-solo-rcconf.img
}
con_latido 82 83 "Preparando el arranque" -- probar_solo_rcconf || true
[ -e /etc/vconsole.conf ] || mv /etc/vconsole.conf.aparte /etc/vconsole.conf
# Con la raíz cifrada, ¿hostonly mete solo el módulo crypt? Desde el
# chroot tiene que darse cuenta por /proc/self/mountinfo y udev.
probar_cifrado() {
	dracut -q --force /tmp/initramfs-cifrado.img "$k1" || true
	if lsinitrd /tmp/initramfs-cifrado.img 2>/dev/null | grep -qE 'cryptroot-ask|/cryptsetup$'; then
		dato "F0-11 PASA: dracut hostonly, corriendo en el chroot, incluyó crypt para la raíz cifrada"
	else
		dato "F0-11 NO PASA: dracut hostonly en el chroot no incluyó crypt; se fuerza con add_dracutmodules"
		cat > /etc/dracut.conf.d/20-pulso-cifrado.conf <<'EOF'
# La raíz está cifrada (lo puso pulso-install --post-copia).
add_dracutmodules+=" crypt "
EOF
	fi
	rm -f /tmp/initramfs-cifrado.img
}
if grep -qvE '^[[:space:]]*(#|$)' /etc/crypttab 2>/dev/null; then
	con_latido 83 84 "Preparando el arranque" -- probar_cifrado || true
fi
analizar_initramfs() { # KERNEL
	lista=$(lsinitrd "/boot/initramfs-$1.img")
	dato "initramfs $1: $(stat -c %s "/boot/initramfs-$1.img") bytes"
	dato "initramfs $1 tema: $(echo "$lista" | grep -c 'plymouth/themes/pulso-prueba/') archivos de pulso-prueba; script.so: $(echo "$lista" | grep -c 'plymouth/script.so')"
	dato "initramfs $1 teclado: $(echo "$lista" | grep -oE 'keymaps/[^ ]+\.map(\.gz)?' | head -n 3 | tr '\n' ' ') | vconsole.conf: $(lsinitrd -f etc/vconsole.conf "/boot/initramfs-$1.img" 2>/dev/null | tr '\n' ' ')"
	dato "initramfs $1 cifrado: $(echo "$lista" | grep -cE 'cryptsetup$|cryptroot-ask') archivos; crypttab: $(lsinitrd -f etc/crypttab "/boot/initramfs-$1.img" 2>/dev/null | grep -v '^#' | tr -s ' ' | tr '\n' ' ')| cmdline.d: $(echo "$lista" | grep -oE 'etc/cmdline.d/[^ ]+' | tr '\n' ' ')"
	dato "initramfs $1 video: $(echo "$lista" | grep -oE '(bochs|virtio-gpu|virtio_gpu|simpledrm|hyperv_drm)[^ ]*\.ko[^ ]*' | sort -u | tr '\n' ' ')"
}
avance=84
for k in $(kernels); do
	con_latido "$avance" $((avance + 5)) "Preparando el arranque del kernel $k" -- \
		dracut --force "/boot/initramfs-$k.img" "$k"
	con_latido $((avance + 5)) $((avance + 6)) "Preparando el arranque del kernel $k" -- \
		analizar_initramfs "$k" || true
	avance=$((avance + 6))
done

# --- 9b. elogind y polkitd: solo por activación de D-Bus ---------------------
# La live los trae como servicios de runit, pero los dos también tienen
# archivo de activación de D-Bus (Exec=elogind --daemon, polkitd
# --no-debug). Si LightDM los pide antes de que runit los arranque,
# dbus-daemon lanza una copia fuera de runit; la de runit no consigue su
# nombre en el bus, sale, y runsv la relanza cada segundo para siempre
# ("down: 0s, want up"; corridas 50611517974 y 50619505226). Sin el
# servicio de runit queda una sola forma de arrancarlos: la de D-Bus, que
# es la que Void usa por defecto. elogind monta solo su cgroup (lo que
# hacía elogind.wrapper) y /run ya es tmpfs.
for s in elogind polkitd; do
	if [ -e "/etc/runit/runsvdir/default/$s" ]; then
		rm -f "/etc/runit/runsvdir/default/$s"
		dato "servicio de runit quitado: $s (lo arranca D-Bus)"
	fi
done

# --- 10. Solo en la CI: el agente de las pruebas en QEMU ---------------------
progreso 96 "Dejando lista la prueba de arranque"
paso "10. Agente de la prueba"
mkdir -p /usr/libexec/pulso-prueba /etc/sv/pulso-prueba /var/lib/pulso-prueba
install -m 755 "$P/agente.sh" /usr/libexec/pulso-prueba/agente
install -m 755 "$P/agente-run" /etc/sv/pulso-prueba/run
ln -sf /etc/sv/pulso-prueba /etc/runit/runsvdir/default/pulso-prueba
install -m 755 "$P/pulso-grub-install-prueba" /usr/local/sbin/pulso-grub-install-prueba
# Fondo de la pantalla de inicio en el azul de la marca: así la prueba
# reconoce LightDM en las capturas.
g=/etc/lightdm/lightdm-gtk-greeter.conf
if grep -q '^\[greeter\]' "$g" 2>/dev/null; then
	sed -i '/^background=/d; /^\[greeter\]/a background=#2563EB' "$g"
else
	printf '[greeter]\nbackground=#2563EB\n' >> "$g"
fi
dato "servicios: $(ls /etc/runit/runsvdir/default | tr '\n' ' ')"
# Los paquetes bajados no se quedan en el disco instalado.
rm -f /var/cache/xbps/*.xbps /var/cache/xbps/*.sig /var/cache/xbps/*.sig2
progreso 100 "Listo"
