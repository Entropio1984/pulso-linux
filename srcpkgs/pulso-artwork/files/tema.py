#!/usr/bin/env python3
"""Pasa a los colores de Pulso el tema oscuro que traen GTK 3 y GTK 4.

Los dos usan la misma paleta: grises, y un azul para lo seleccionado. Cada
gris se cambia por un azul noche más oscuro y cada azul por el de la marca;
el rojo, el verde y el naranja quedan igual. Así no hay que mantener una
copia del tema: sale del GTK que publica Void.

Uso: tema.py CARPETA_DEL_RECURSO < tema-oscuro.css > gtk.css
"""
import colorsys
import re
import sys

# Claridad de cada gris de GTK y la que le toca: bordes, listas y campos,
# ventanas, grises medios.
CLARIDAD = [(0, 0), (.106, .088), (.176, .122), (.208, .163), (.5, .46)]
NOCHE = 226 / 360
AZUL_GTK = colorsys.rgb_to_hls(0x15 / 255, 0x53 / 255, 0x9E / 255)
AZUL = colorsys.rgb_to_hls(0x25 / 255, 0x63 / 255, 0xEB / 255)


def pulso(r, g, b):
    h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
    if max(r, g, b) - min(r, g, b) <= 4:
        if l < .5:
            (x0, y0), (x1, y1) = next(p for p in zip(CLARIDAD, CLARIDAD[1:]) if l <= p[1][0])
            h, l, s = NOCHE, y0 + (y1 - y0) * (l - x0) / (x1 - x0), .5
        elif l < .97:
            h, s = NOCHE, .5 if l > .8 else .12
    elif abs(h - AZUL_GTK[0]) < .03:
        h, l, s = AZUL[0], min(.95, l * AZUL[1] / AZUL_GTK[1]), AZUL[2]
    return tuple(round(c * 255) for c in colorsys.hls_to_rgb(h, l, s))


def main():
    css = sys.stdin.read()
    for falta in "#353535", "#2d2d2d", "#15539e", 'url("assets/':
        if falta not in css:
            sys.exit(f"El tema de GTK cambió: no tiene {falta}")
    css = re.sub(r"#([0-9a-fA-F]{6})\b", lambda m: "#%02x%02x%02x" % pulso(*bytes.fromhex(m[1])), css)
    css = re.sub(r"rgba\((\d+), (\d+), (\d+),", lambda m: "rgba(%d, %d, %d," % pulso(*map(int, m.groups())), css)
    print(css.replace('url("assets/', f'url("resource://{sys.argv[1]}/assets/'))


if __name__ == "__main__":
    main()
