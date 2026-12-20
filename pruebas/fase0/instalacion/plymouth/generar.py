#!/usr/bin/env python3
"""Dibuja las imágenes del tema de Plymouth de prueba (fase 0, F0-16).

Es el pedido de contraseña que Julián aprobó el 20-12-2026 (campo con
candado y puntos, sin texto) y una línea de pulso en lugar del logo: el
tema definitivo, con el isotipo, es de la fase 1. Así el repositorio no
lleva imágenes de la marca.

Uso: python3 -I generar.py DESTINO   (escribe los PNG en DESTINO)
"""
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

FONDO = (7, 11, 26)            # #070B1A
ELEVADO = (14, 22, 48)         # #0E1630
CIAN = (0, 212, 255)
AZUL = (37, 99, 235)
VIOLETA = (124, 58, 237)
PUNTO = (230, 247, 255)
SS = 4                         # supermuestreo

CAMPO_W, CAMPO_H = 440, 68
PUNTO_D, PUNTO_M = 13, 10      # diámetro y margen del resplandor
LINEA_W, LINEA_H = 560, 160


def degradado(x):
    """Cian, azul, violeta, de 0 a 1."""
    tramos = [CIAN, AZUL, VIOLETA]
    pos = min(max(x, 0.0), 1.0) * (len(tramos) - 1)
    i = min(int(pos), len(tramos) - 2)
    f = pos - i
    return tuple(round(tramos[i][c] * (1 - f) + tramos[i + 1][c] * f) for c in range(3))


def campo():
    W, H = CAMPO_W * SS, CAMPO_H * SS
    r = H // 2
    borde = Image.new("L", (W, H), 0)
    ImageDraw.Draw(borde).rounded_rectangle([0, 0, W - 1, H - 1], radius=r, fill=255)
    relleno = Image.new("L", (W, H), 0)
    g = 2 * SS
    ImageDraw.Draw(relleno).rounded_rectangle([g, g, W - 1 - g, H - 1 - g], radius=r - g, fill=255)
    color = Image.new("RGB", (W, H))
    pix = color.load()
    for x in range(W):
        c = degradado(x / (W - 1))
        for y in range(H):
            pix[x, y] = c
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    img.paste(Image.new("RGBA", (W, H), ELEVADO + (255,)), (0, 0), relleno)
    aro = Image.composite(borde, Image.new("L", (W, H), 0), Image.eval(relleno, lambda v: 255 - v))
    img.paste(color.convert("RGBA"), (0, 0), aro)
    # Candado en cian.
    d = ImageDraw.Draw(img)
    cx, cy = 38 * SS, (CAMPO_H // 2 + 4) * SS
    cw, ch = 22 * SS, 17 * SS
    aw = 14 * SS
    d.arc([cx - aw // 2, cy - ch // 2 - 12 * SS, cx + aw // 2, cy - ch // 2 + 6 * SS],
          start=180, end=360, fill=CIAN + (255,), width=3 * SS)
    d.line([cx - aw // 2 + SS, cy - ch // 2 - 3 * SS, cx - aw // 2 + SS, cy - ch // 2 + SS], fill=CIAN + (255,), width=3 * SS)
    d.line([cx + aw // 2 - SS, cy - ch // 2 - 3 * SS, cx + aw // 2 - SS, cy - ch // 2 + SS], fill=CIAN + (255,), width=3 * SS)
    d.rounded_rectangle([cx - cw // 2, cy - ch // 2, cx + cw // 2, cy + ch // 2], radius=4 * SS, fill=CIAN + (255,))
    d.ellipse([cx - 2 * SS, cy - 3 * SS, cx + 2 * SS, cy + SS], fill=ELEVADO + (255,))
    return img.resize((CAMPO_W, CAMPO_H), Image.LANCZOS)


def punto():
    D = PUNTO_D + 2 * PUNTO_M
    halo = Image.new("L", (D * SS, D * SS), 0)
    ImageDraw.Draw(halo).ellipse([PUNTO_M * SS, PUNTO_M * SS, (PUNTO_M + PUNTO_D) * SS - 1,
                                  (PUNTO_M + PUNTO_D) * SS - 1], fill=255)
    halo = halo.resize((D, D), Image.LANCZOS)
    resplandor = halo.filter(ImageFilter.GaussianBlur(4)).point(lambda v: min(255, int(v * 0.8)))
    img = Image.new("RGBA", (D, D), CIAN + (0,))
    img.putalpha(resplandor)
    nucleo = Image.new("RGBA", (D, D), PUNTO + (255,))
    img.paste(nucleo, (0, 0), halo)
    return img


def cursor():
    return Image.new("RGBA", (2, 26), CIAN + (230,))


def altura(x):
    """Latido (complejo PQRST), como generar-pulso.py de Lázaro."""
    def campana(c, a, h):
        return h * math.exp(-((x - c) / a) ** 2)
    return (campana(0.38, 0.025, 0.12) + campana(0.47, 0.008, -0.18) + campana(0.50, 0.010, 1.00)
            + campana(0.53, 0.010, -0.35) + campana(0.64, 0.040, 0.22))


def linea(ancho_trazo, desenfoque, alfa):
    W, H = LINEA_W * SS, LINEA_H * SS
    img = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(img)
    pasos = 800
    pts = [(i / pasos * (W - 1), H / 2 - altura(i / pasos) * (H / 2 - 16 * SS)) for i in range(pasos + 1)]
    d.line(pts, fill=255, width=ancho_trazo * SS, joint="curve")
    img = img.resize((LINEA_W, LINEA_H), Image.LANCZOS)
    if desenfoque:
        img = img.filter(ImageFilter.GaussianBlur(desenfoque))
        m = img.getextrema()[1] or 1
        img = img.point(lambda v: min(255, int(v * 255 / m)))
    out = Image.new("RGBA", (LINEA_W, LINEA_H), CIAN + (0,))
    out.putalpha(img.point(lambda v: int(v * alfa)))
    return out


def main():
    destino = sys.argv[1]
    os.makedirs(destino, exist_ok=True)
    campo().save(os.path.join(destino, "campo.png"))
    punto().save(os.path.join(destino, "punto.png"))
    cursor().save(os.path.join(destino, "cursor.png"))
    linea(4, 0, 1.0).save(os.path.join(destino, "linea.png"))
    linea(10, 12, 0.9).save(os.path.join(destino, "brillo.png"))


if __name__ == "__main__":
    main()
