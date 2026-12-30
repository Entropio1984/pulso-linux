#!/usr/bin/env python3
"""Dibuja las imágenes del menú de arranque de Pulso (theme.txt).

- fondo.jpg: el fondo de GRUB del kit de marca, con el logo arriba. Van en
  una sola imagen para que GRUB los lleve juntos al tamaño de la pantalla:
  por separado, el logo se deformaría.
- elegido_*.png: el recuadro de la entrada elegida, en nueve pedazos. GRUB
  deja las esquinas como están y estira el resto. normal_*.png es el mismo,
  transparente: sin él, GRUB corre de lugar el texto de la elegida.
- espera_c.png y espera-lleno_c.png: la línea de la cuenta regresiva. GRUB
  no la deja hacer más baja que un renglón: el resto es transparente.

JPEG y no PNG: pesa seis veces menos, y en una BIOS que lee la memoria USB
a 1 MB por segundo eso se nota.

Uso: python3 -I generar.py FONDO LOGO DESTINO
"""
import sys

from PIL import Image, ImageDraw

LOGO_Y = 150              # a 1080 líneas
AZUL = (37, 99, 235)      # #2563EB
ELEVADO = (22, 32, 63)    # #16203F
RADIO = 10
RENGLON, LINEA = 26, 4    # alto de la cuenta regresiva y de lo que se ve
SS = 8                    # supermuestreo para el borde redondeado


def fondo(ruta, logo, destino):
    img = Image.open(ruta).convert("RGBA")
    logo = Image.open(logo).convert("RGBA")
    img.alpha_composite(logo, ((img.width - logo.width) // 2, LOGO_Y))
    img.convert("RGB").save(f"{destino}/fondo.jpg", quality=92, subsampling=0)


def recuadros(destino):
    lado = 3 * RADIO
    grande = Image.new("L", (lado * SS, lado * SS), 0)
    ImageDraw.Draw(grande).rounded_rectangle(
        (0, 0, lado * SS - 1, lado * SS - 1), RADIO * SS, fill=255)
    img = Image.new("RGBA", (lado, lado), AZUL + (0,))
    img.putalpha(grande.resize((lado, lado), Image.LANCZOS))
    cortes = {"n": (1, 0), "s": (1, 2), "w": (0, 1), "e": (2, 1), "c": (1, 1),
              "nw": (0, 0), "ne": (2, 0), "sw": (0, 2), "se": (2, 2)}
    for nombre, (x, y) in cortes.items():
        img.crop((x * RADIO, y * RADIO, (x + 1) * RADIO, (y + 1) * RADIO)).save(
            f"{destino}/elegido_{nombre}.png")
        Image.new("RGBA", (RADIO, RADIO)).save(f"{destino}/normal_{nombre}.png")


def espera(destino):
    for nombre, color in (("espera", ELEVADO), ("espera-lleno", AZUL)):
        img = Image.new("RGBA", (1, RENGLON), color + (0,))
        for y in range((RENGLON - LINEA) // 2, (RENGLON + LINEA) // 2):
            img.putpixel((0, y), color + (255,))
        img.save(f"{destino}/{nombre}_c.png")


fondo(sys.argv[1], sys.argv[2], sys.argv[3])
recuadros(sys.argv[3])
espera(sys.argv[3])
