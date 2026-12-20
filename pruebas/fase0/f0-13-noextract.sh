#!/bin/bash
# F0-13: recorte de idiomas con noextract (cambio 14 del plan). La regla
# general va en /etc/xbps.d/10-pulso-trim.conf y las excepciones en
# 11-pulso-language.conf. Se comprueba qué ve después xbps-query, si
# xbps-pkgdb da el paquete por roto, que una excepción nueva hace
# aparecer los .mo al reinstalar, y que una excepción puesta ANTES de la
# regla general no sirve (en xbps gana el último patrón que coincide).
# Corre como root en el contenedor de Void ya preparado.
set -uo pipefail
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=comun.sh
. "$RAIZ/pruebas/fase0/comun.sh"
iniciar_prueba f0-13

PAQ=nano
MO=/usr/share/locale/%s/LC_MESSAGES/nano.mo
mo() { printf "$MO" "$1"; }

if xbps-query "$PAQ" >/dev/null 2>&1; then
	xbps-remove -Ry "$PAQ"
fi

cat > /etc/xbps.d/10-pulso-trim.conf <<'EOF'
noextract=/usr/share/locale/*
EOF
cat > /etc/xbps.d/11-pulso-language.conf <<'EOF'
noextract=!/usr/share/locale/en*
noextract=!/usr/share/locale/es*
noextract=!/usr/share/locale/pt*
EOF

xbps-install -y "$PAQ" | tee /tmp/f0-13-instalar.txt
grep -c "won't be extracted" /tmp/f0-13-instalar.txt | xargs -I{} echo "archivos no extraídos según xbps: {}"

[ -f "$(mo es)" ] && pasa "es: $(mo es) se extrajo (excepción en 11-pulso-language.conf)" \
	|| falla "es: falta $(mo es)"
[ -f "$(mo pt_BR)" ] && pasa "pt_BR: $(mo pt_BR) se extrajo" \
	|| falla "pt_BR: falta $(mo pt_BR)"
[ ! -e "$(mo fr)" ] && pasa "fr: $(mo fr) no se extrajo (regla de 10-pulso-trim.conf)" \
	|| falla "fr: $(mo fr) se extrajo"

# Qué sabe xbps de los archivos que no extrajo.
if xbps-query -f "$PAQ" | grep "/usr/share/locale/fr/" >/dev/null; then
	dato "xbps-query -f $PAQ SÍ lista los .mo no extraídos (la base de datos los conserva)"
else
	dato "xbps-query -f $PAQ NO lista los .mo no extraídos"
fi
if xbps-query -o "$(mo fr)" | grep "^$PAQ" >/dev/null; then
	dato "xbps-query -o $(mo fr) encuentra al dueño aunque el archivo no exista"
else
	dato "xbps-query -o $(mo fr) no encuentra dueño"
fi
if xbps-pkgdb "$PAQ" > /tmp/f0-13-pkgdb.txt 2>&1; then
	pasa "xbps-pkgdb $PAQ no da el paquete por roto"
else
	dudosa "xbps-pkgdb $PAQ se queja de los archivos no extraídos: $(head -c 300 /tmp/f0-13-pkgdb.txt | tr '\n' ' ')"
fi

# Excepción nueva (lo que hará pulso-language al agregar un idioma).
echo 'noextract=!/usr/share/locale/fr*' >> /etc/xbps.d/11-pulso-language.conf
xbps-install -fy "$PAQ" >/dev/null
[ -f "$(mo fr)" ] && pasa "fr: tras agregar la excepción y reinstalar (xbps-install -f), $(mo fr) aparece" \
	|| falla "fr: tras la excepción y xbps-install -f sigue faltando $(mo fr)"

# Orden equivocado: excepción en un archivo que se lee ANTES de la regla.
echo 'noextract=!/usr/share/locale/de*' > /etc/xbps.d/09-pulso-mal-orden.conf
xbps-install -fy "$PAQ" >/dev/null
[ ! -e "$(mo de)" ] && pasa "control: una excepción en 09-*.conf (antes de 10-pulso-trim.conf) no sirve; $(mo de) no se extrae" \
	|| falla "control: la excepción de 09-*.conf funcionó; el orden de los archivos no importa como se creía"

rm -f /etc/xbps.d/09-pulso-mal-orden.conf /etc/xbps.d/10-pulso-trim.conf /etc/xbps.d/11-pulso-language.conf
terminar_prueba
