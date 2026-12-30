# shellcheck shell=sh
# Traducción de los textos de los programas de shell de Pulso (viene de
# Lázaro Linux). Se usa así:
#
#   TEXTOS=pulso-base
#   . /usr/share/pulso/texto.sh
#   printf '%s\n' "$(_ 'Listo.')"
#
# Los textos se escriben en español en el programa. Las traducciones están
# en /usr/share/pulso/idiomas/$TEXTOS/<idioma>.po, en el formato de gettext.
# Si el idioma es español sale el texto tal cual; si no hay archivo para el
# idioma, sale en inglés, que más gente entiende.
# Un "\n" escrito en el texto es un salto de línea.

# Archivo del idioma de la sesión, o vacío (español).
pulso_texto_archivo() {
	_pt_i="${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"
	_pt_i="${_pt_i%%.*}"
	_pt_i="${_pt_i%%@*}"
	case "$_pt_i" in
		"" | C | POSIX | es | es_*) return 0 ;;
	esac
	_pt_d="${PULSO_IDIOMAS:-/usr/share/pulso/idiomas}/${TEXTOS:-pulso-base}"
	for _pt_f in "$_pt_d/$_pt_i.po" "$_pt_d/${_pt_i%%_*}.po" "$_pt_d/${_pt_i%%_*}"_*.po "$_pt_d/en.po"; do
		[ -r "$_pt_f" ] && { printf '%s' "$_pt_f"; return 0; }
	done
	return 0
}
PULSO_TEXTO_PO="$(pulso_texto_archivo)"

_() {
	if [ -z "$PULSO_TEXTO_PO" ]; then
		_pt_t=$1
		while :; do
			case $_pt_t in
				*\\n*) printf '%s\n' "${_pt_t%%\\n*}"; _pt_t=${_pt_t#*\\n} ;;
				*) break ;;
			esac
		done
		printf '%s' "$_pt_t"
		return 0
	fi
	PT_CLAVE="$1" awk '
		# Las comillas y barras de un texto de .po, a texto normal.
		function sin_escapes(s,    r, c, i) {
			r = ""
			for (i = 1; i <= length(s); i++) {
				c = substr(s, i, 1)
				if (c == "\\" && i < length(s)) {
					i++; c = substr(s, i, 1)
					if (c == "n") c = "\n"
					else if (c == "t") c = "\t"
				}
				r = r c
			}
			return r
		}
		function cadena(l) { sub(/^[^"]*"/, "", l); sub(/"[ \t]*$/, "", l); return sin_escapes(l) }
		function cerrar() {
			# Las dudosas ("#, fuzzy") no se usan: sale el original.
			if (hallado == "" && estado == "str" && id == clave && str != "" && !dudosa) hallado = str
			return hallado != ""
		}
		BEGIN {
			clave = ENVIRON["PT_CLAVE"]
			gsub(/\\n/, "\n", clave)
		}
		/^msgid / { if (cerrar()) exit; estado = "id"; id = cadena($0); str = ""; dudosa = marca; marca = 0; next }
		/^msgstr / { estado = "str"; str = cadena($0); next }
		/^"/ { if (estado == "id") id = id cadena($0); else if (estado == "str") str = str cadena($0); next }
		/^#,.*fuzzy/ { if (cerrar()) exit; estado = ""; marca = 1; next }
		/^[ \t]*(#|$)/ { if (cerrar()) exit; estado = ""; next }
		END {
			# Con "exit" se llega aquí ya con el texto hallado.
			if (hallado == "") cerrar()
			if (hallado != "") printf "%s", hallado
			else printf "%s", clave
		}' "$PULSO_TEXTO_PO"
}
