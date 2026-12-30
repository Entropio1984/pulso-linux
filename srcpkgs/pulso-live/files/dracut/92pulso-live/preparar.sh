#!/bin/sh
# Lo que se eligió en el menú, antes de que dracut lea la línea del kernel.

case $(getarg pulso.idioma=) in
	en) LANG=en_US.UTF-8 ;;
	pt) LANG=pt_BR.UTF-8 ;;
	*) LANG=es_CO.UTF-8 ;;
esac
echo "LANG=$LANG" > /etc/locale.conf

# "Copiado a la memoria": pulso.copiar trae lo que pesa el sistema, en MiB.
# La copia la hace dracut. Tiene que sobrar 1 GiB para usarlo: si no, dracut
# abriría una consola, y aquí se sigue desde la memoria USB y se avisa en el
# escritorio.
copiar=$(getarg pulso.copiar=)
if [ -n "$copiar" ]; then
	mkdir -p /run/pulso
	ram=$(($(sed -n 's/^MemTotal: *\([0-9]*\).*/\1/p' /proc/meminfo) / 1024))
	if [ $((ram - copiar)) -ge 1024 ]; then
		echo rd.live.ram=1 > /etc/cmdline.d/92-pulso-live.conf
		/usr/libexec/pulso-avance "$copiar" &
		echo si > /run/pulso/copia
	else
		echo no > /run/pulso/copia
	fi
fi
unset LANG copiar ram
