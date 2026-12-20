#!/usr/bin/env python3
"""Dibuja las imágenes del tema de Plymouth de prueba (fase 0, F0-16).

Lleva a capas de Plymouth la vista previa que Julián aprobó el 20-12-2026:
el isotipo sin tocar, la luz que corre por la línea, el destello de la P
con el aura de sus colores y la onda; y el pedido de la clave del disco
(campo con candado y un punto por tecla, sin texto). Las cuentas son las
de la vista previa (vista-previa.py y vista-previa-luks.py, en los
archivos del proyecto), a 1080 líneas; el tema escala todo a la altura de
la pantalla.

Plymouth pone cada imagen encima de lo que hay debajo; la vista previa, en
cambio, suma luz. Para que den lo mismo, cada capa de luz se guarda con el
alfa justo para que, puesta sobre lo que tiene debajo (el fondo, o el
fondo con el logo), sume esa luz. La opacidad del sprite la escala.

Imágenes:
- logo.png, destello.png, respiro.png: en el mismo lienzo, así se escalan
  igual y quedan alineadas. destello: la línea entera y el logo más
  claros; respiro: la línea mientras se espera la clave.
- luz-0.png ... luz-N.png: la luz que corre por la línea, un cuadro cada
  1/25 s, en un lienzo propio.
- aura.png: el resplandor con los colores del logo y el halo, detrás del
  logo, a un cuarto del tamaño (es todo desenfoque).
- onda.png: la onda elíptica, centrada en la P; el tema la agranda.
- campo.png, campo-destello.png, punto.png, pop.png, cursor.png: el
  pedido de la clave.

Además completa pulso-prueba.script (al lado de este archivo) con los
valores que dependen del dibujo y lo deja en DESTINO.

Uso: python3 -I generar.py ISOTIPO DESTINO
"""
import math
import os
import re
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

FONDO = np.array([7, 11, 26], np.float32)            # #070B1A
CIAN = np.array([0, 212, 255], np.float32)           # #00D4FF
AZUL = np.array([37, 99, 235], np.float32)           # #2563EB
VIOLETA = np.array([124, 58, 237], np.float32)       # #7C3AED
NUCLEO = np.array([215, 248, 255], np.float32)       # cian casi blanco
ELEVADO = np.array([14, 22, 48], np.float32)         # #0E1630
PUNTO = np.array([230, 247, 255], np.float32)

ANCHO_LOGO = 560          # a 1080 líneas; centro del logo al 45 % del alto
MARGEN = 340              # espacio para el aura y la onda
FPS_LUZ = 25
CICLO = 3.0
T_SALIDA, T_LLEGADA = 0.30, 1.45      # el pulso recorre la línea
SUBIDA, BAJADA = 0.07, 0.38            # subida y caída del destello
APAGADO = 0.55                         # la estela se apaga al llegar
P_REL = (0.56, 0.46)                   # centro de la P, relativo al logo
R_ONDA = 1.65                          # radio de onda.png (va de 1.2 a 2.1)

CAMPO_W, CAMPO_H, CAMPO_M = 440, 68, 40
PUNTO_D, PUNTO_M = 13, 22
SS = 4                                 # supermuestreo para dibujar liso


def suave(v):
    v = np.clip(v, 0, 1)
    return v * v * (3 - 2 * v)


def cargar(ruta):
    """El isotipo recortado a lo que se ve y la máscara de su línea de
    pulso (el cian puro a la izquierda de la P y la franja que la
    atraviesa; proporciones medidas sobre el original de 1774x970)."""
    img = Image.open(ruta).convert("RGBA")
    a = np.asarray(img)
    caja = Image.fromarray(a[..., 3]).point(lambda v: 255 if v > 20 else 0).getbbox()
    a = a[caja[1]:caja[3], caja[0]:caja[2]].astype(np.int32)
    R, G, B, A = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    H, W = A.shape
    yy, xx = np.mgrid[0:H, 0:W]
    cian = (A > 100) & (R < 70) & (G > 170) & (B > 225)
    fx, fy = W / 1774, H / 970
    zona = (((xx < 700 * fx) & (yy >= 150 * fy) & (yy <= 640 * fy))
            | ((xx >= 700 * fx) & (xx <= 1290 * fx) & (yy >= 412 * fy) & (yy <= 472 * fy)))
    linea = (cian & zona).astype(np.uint8) * 255
    return Image.fromarray(a.astype(np.uint8), "RGBA"), Image.fromarray(linea, "L")


def desenfocar(mapa, radio):
    """Resplandor calculado a un cuarto del tamaño (igual de suave)."""
    h, w = mapa.shape
    img = Image.fromarray(np.clip(mapa * 255, 0, 255).astype(np.uint8), "L")
    chico = img.resize((max(1, w // 4), max(1, h // 4)), Image.BILINEAR)
    chico = chico.filter(ImageFilter.GaussianBlur(radio / 4))
    return np.asarray(chico.resize((w, h), Image.BILINEAR)).astype(np.float32) / 255


def preparar(ruta):
    logo, linea = cargar(ruta)
    tam = (ANCHO_LOGO, round(logo.height * ANCHO_LOGO / logo.width))
    logo = logo.resize(tam, Image.LANCZOS)
    linea = linea.resize(tam, Image.LANCZOS)
    w, h = tam
    rw, rh = w + 2 * MARGEN, h + 2 * MARGEN
    la = np.asarray(logo).astype(np.float32) / 255
    alfa = np.zeros((rh, rw), np.float32)
    alfa[MARGEN:MARGEN + h, MARGEN:MARGEN + w] = la[..., 3]
    color = np.zeros((rh, rw, 3), np.float32)
    color[MARGEN:MARGEN + h, MARGEN:MARGEN + w] = la[..., :3] * 255
    premult = color * alfa[..., None]
    aura = np.stack([desenfocar(premult[..., i] / 255, 34) for i in range(3)], axis=-1) * 255
    m = np.zeros((rh, rw), np.float32)
    m[MARGEN:MARGEN + h, MARGEN:MARGEN + w] = np.asarray(linea).astype(np.float32) / 255
    cols = np.where(m.max(axis=0) > 0.2)[0]
    pcx, pcy = MARGEN + P_REL[0] * w, MARGEN + P_REL[1] * h
    yy, xx = np.mgrid[0:rh, 0:rw].astype(np.float32)
    d2 = ((xx - pcx) / (0.62 * w)) ** 2 + ((yy - pcy) / (0.62 * h)) ** 2
    halo = np.exp(-d2 * 2.2)
    # Lo que queda en reposo: el fondo con el logo encima.
    reposo = FONDO * (1 - alfa[..., None]) + color * alfa[..., None]
    return dict(w=w, h=h, rw=rw, rh=rh, alfa=alfa, color=color, aura=aura, m=m,
                x_ini=int(cols.min()), x_fin=int(cols.max()), halo=halo, reposo=reposo,
                centro=(MARGEN + w / 2, MARGEN + h / 2))


def luz_de_linea(luz, calor):
    """La luz que suma la línea (RGB), como en la vista previa."""
    brillo = desenfocar(luz, 14)
    ancho = desenfocar(luz, 44)
    cometa = desenfocar(calor, 22)
    return (CIAN * (brillo * 0.95 + ancho * 0.55 + cometa * 1.3)[..., None]
            + NUCLEO * (luz * 0.55 + calor * 1.0)[..., None])


def capa_sobre(debajo, objetivo):
    """RGBA que, puesta encima de DEBAJO, da OBJETIVO (que solo suma luz).
    Con opacidad o, el resultado es DEBAJO + o * (OBJETIVO - DEBAJO)."""
    objetivo = np.clip(objetivo, 0, 255)
    suma = np.clip(objetivo - debajo, 0, None)
    lugar = 255 - debajo
    a = np.where(lugar > 0.5, suma / np.maximum(lugar, 1e-6), 0).max(axis=-1)
    a8 = np.round(np.clip(a, 0, 1) * 255)
    a = a8 / 255
    rgb = np.where(a[..., None] > 0, debajo + suma / np.maximum(a[..., None], 1e-6), 0)
    return np.dstack([np.clip(np.round(rgb), 0, 255), a8]).astype(np.uint8)


def caja_alfa(rgba):
    """(x0, y0, x1, y1) de lo que no es transparente, o None."""
    ys, xs = np.nonzero(rgba[..., 3])
    if len(xs) == 0:
        return None
    return int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1


def unir(cajas):
    cajas = [c for c in cajas if c]
    return (min(c[0] for c in cajas), min(c[1] for c in cajas),
            max(c[2] for c in cajas), max(c[3] for c in cajas))


def guardar(rgba, ruta):
    Image.fromarray(rgba, "RGBA").save(ruta)


def cuadros_luz(p):
    """La estela en cada cuadro, de T_SALIDA - 0.05 a T_LLEGADA."""
    x = np.arange(p["rw"], dtype=np.float32)
    cuadros = []
    n = int(round((T_LLEGADA - (T_SALIDA - 0.05)) * FPS_LUZ))
    for i in range(n + 1):
        t = T_SALIDA - 0.05 + i / FPS_LUZ
        avance = (t - T_SALIDA) / (T_LLEGADA - T_SALIDA)
        cabeza = p["x_ini"] - 30 + (p["x_fin"] - p["x_ini"] + 40) * (
            0.15 * suave(avance) + 0.85 * np.clip(avance, 0, 1))
        d = cabeza - x
        estela = np.where(d >= 0, np.exp(-np.clip(d, 0, None) / 150.0), np.exp(-(d / 7.0) ** 2))
        punta = np.exp(-(d / 10.0) ** 2)
        luz = p["m"] * estela[None, :]
        calor = p["m"] * punta[None, :]
        cuadros.append(capa_sobre(p["reposo"], p["reposo"] + luz_de_linea(luz, calor)))
    return cuadros


def capa_destello(p):
    """Con el destello entero (f = 1): el logo un 22 % más claro y la línea
    entera encendida. Va encima del logo."""
    a = p["alfa"][..., None]
    objetivo = FONDO * (1 - a) + p["color"] * 1.22 * a + luz_de_linea(p["m"] * 0.85, np.zeros_like(p["m"]))
    return capa_sobre(p["reposo"], objetivo)


def capa_respiro(p):
    """La línea mientras se espera la clave, en lo más alto del respiro."""
    luz = CIAN * (desenfocar(p["m"] * 0.35, 18) * 0.9)[..., None]
    return capa_sobre(p["reposo"], p["reposo"] + luz)


def capa_aura(p):
    """Detrás del logo, con el destello entero: el halo azul y cian y el
    aura con los colores del logo. Devuelve la capa a un cuarto del
    tamaño, centrada en el centro del logo."""
    suma = (CIAN * 0.5 + AZUL * 0.5) * (p["halo"] * 0.30)[..., None] + p["aura"] * 1.25
    caja = caja_alfa(capa_sobre(FONDO, FONDO + suma))
    cx, cy = p["centro"]
    # Simétrica alrededor del centro y múltiplo de 8, para reducirla a un
    # cuarto sin correr el centro.
    mx = int(math.ceil(max(cx - caja[0], caja[2] - cx) / 4) * 4)
    my = int(math.ceil(max(cy - caja[1], caja[3] - cy) / 4) * 4)
    x0, y0 = int(cx - mx), int(cy - my)
    w, h = 2 * mx, 2 * my
    if x0 < 0 or y0 < 0 or x0 + w > p["rw"] or y0 + h > p["rh"]:
        sys.exit("generar.py: el aura no entra en el margen (MARGEN)")
    chico = suma[y0:y0 + h, x0:x0 + w].reshape(h // 4, 4, w // 4, 4, 3).mean(axis=(1, 3))
    return capa_sobre(np.broadcast_to(FONDO, chico.shape), FONDO + chico)


def capa_onda(p):
    """La onda con radio R_ONDA (en mitades del logo), centrada."""
    w, h = p["w"], p["h"]
    mx = int(math.ceil((R_ONDA + 0.12) * 0.5 * w))
    my = int(math.ceil((R_ONDA + 0.12) * 0.5 * h))
    yy, xx = np.mgrid[0:2 * my, 0:2 * mx].astype(np.float32) + 0.5
    dist = np.sqrt(((xx - mx) / (0.5 * w)) ** 2 + ((yy - my) / (0.5 * h)) ** 2)
    onda = np.exp(-((dist - R_ONDA) / 0.03) ** 2) * 0.28
    fondo = np.broadcast_to(FONDO, onda.shape + (3,))
    return capa_sobre(fondo, fondo + CIAN * onda[..., None])


def degradado_horizontal(w, h):
    x = np.linspace(0, 1, w, dtype=np.float32)
    colores = np.array([CIAN, AZUL, VIOLETA], np.float32)
    pos = x * 2
    i = np.minimum(pos.astype(int), 1)
    f = (pos - i)[:, None]
    fila = colores[i] * (1 - f) + colores[i + 1] * f
    return np.repeat(fila[None, :, :], h, axis=0)


def campo():
    """Campo redondeado con borde en degradado y candado (vista-previa-luks),
    con margen para el destello del borde. Devuelve (campo, destello)."""
    m = CAMPO_M
    W, H = (CAMPO_W + 2 * m) * SS, (CAMPO_H + 2 * m) * SS
    r = CAMPO_H * SS // 2
    caja = [m * SS, m * SS, (m + CAMPO_W) * SS, (m + CAMPO_H) * SS]
    borde = Image.new("L", (W, H), 0)
    ImageDraw.Draw(borde).rounded_rectangle(caja, radius=r, fill=255)
    relleno = Image.new("L", (W, H), 0)
    g = 2 * SS
    ImageDraw.Draw(relleno).rounded_rectangle(
        [caja[0] + g, caja[1] + g, caja[2] - g, caja[3] - g], radius=r - g, fill=255)
    a_borde = np.asarray(borde, np.float32) / 255
    a_relleno = np.asarray(relleno, np.float32) / 255
    rgb = degradado_horizontal(W, H) * (a_borde - a_relleno)[..., None] + ELEVADO * a_relleno[..., None]
    cand = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(cand)
    cx, cy = (m + 38) * SS, (m + CAMPO_H // 2 + 4) * SS
    cw, ch, aw = 22 * SS, 17 * SS, 14 * SS
    d.rounded_rectangle([cx - cw // 2, cy - ch // 2, cx + cw // 2, cy + ch // 2], radius=4 * SS, fill=255)
    d.arc([cx - aw // 2, cy - ch // 2 - 12 * SS, cx + aw // 2, cy - ch // 2 + 6 * SS],
          start=180, end=360, fill=255, width=3 * SS)
    d.line([cx - aw // 2 + SS, cy - ch // 2 - 3 * SS, cx - aw // 2 + SS, cy - ch // 2 + SS], fill=255, width=3 * SS)
    d.line([cx + aw // 2 - SS, cy - ch // 2 - 3 * SS, cx + aw // 2 - SS, cy - ch // 2 + SS], fill=255, width=3 * SS)
    d.ellipse([cx - 2 * SS, cy - 3 * SS, cx + 2 * SS, cy + SS], fill=0)
    a_cand = np.asarray(cand, np.float32) / 255
    rgb = rgb * (1 - a_cand[..., None]) + CIAN * a_cand[..., None]
    alfa = np.maximum(a_borde, a_cand)
    tam = (CAMPO_W + 2 * m, CAMPO_H + 2 * m)
    img = Image.fromarray(np.dstack([rgb, alfa * 255]).clip(0, 255).astype(np.uint8), "RGBA").resize(tam, Image.LANCZOS)
    aro = Image.fromarray(((a_borde - a_relleno) * 255).clip(0, 255).astype(np.uint8), "L").resize(tam, Image.LANCZOS)
    halo = np.asarray(aro.filter(ImageFilter.GaussianBlur(9)), np.float32) / 255
    aro = np.asarray(aro, np.float32) / 255
    halo /= max(float(halo.max()), 1e-6)
    a_dest = np.clip(aro * 0.9 + halo * 0.45, 0, 1)
    destello = np.dstack([np.broadcast_to(CIAN, a_dest.shape + (3,)), a_dest * 255])
    return np.asarray(img), np.round(destello).astype(np.uint8)


def puntos():
    """El punto con su resplandor (punto.png) y el resplandor de más que
    tiene un punto recién escrito (pop.png), del mismo tamaño."""
    D = PUNTO_D + 2 * PUNTO_M
    im = Image.new("L", (D * SS, D * SS), 0)
    ImageDraw.Draw(im).ellipse([PUNTO_M * SS, PUNTO_M * SS, (PUNTO_M + PUNTO_D) * SS - 1,
                                (PUNTO_M + PUNTO_D) * SS - 1], fill=255)
    im = im.resize((D, D), Image.LANCZOS)
    nucleo = np.asarray(im, np.float32) / 255
    resp = np.asarray(im.filter(ImageFilter.GaussianBlur(6)), np.float32) / 255
    resp /= max(float(resp.max()), 1e-6)
    brillo = resp * 0.30
    # El punto encima de su resplandor, en una sola imagen.
    a = nucleo + brillo * (1 - nucleo)
    rgb = (PUNTO * nucleo[..., None] + CIAN * (brillo * (1 - nucleo))[..., None]) / np.maximum(a, 1e-6)[..., None]
    punto = np.dstack([np.clip(rgb, 0, 255), a * 255])
    pop = np.dstack([np.broadcast_to(CIAN, resp.shape + (3,)), np.clip(resp * 0.30 * 0.8, 0, 1) * 255])
    return np.round(punto).astype(np.uint8), np.round(pop).astype(np.uint8)


def curva_destello():
    """Opacidad del destello en cada tic (50 por segundo) del ciclo:
    sube rápido, cae despacio y se apaga antes del ciclo siguiente."""
    valores = []
    for tic in range(int(CICLO * 50)):
        t = tic / 50
        if t < T_LLEGADA:
            f = 0.0
        elif t < T_LLEGADA + SUBIDA:
            f = float(suave((t - T_LLEGADA) / SUBIDA))
        else:
            f = math.exp(-(t - T_LLEGADA - SUBIDA) / BAJADA)
        f *= 1 - float(suave((t - 2.3) / 0.4))
        valores.append(round(f, 4))
    return valores


def main():
    ruta, destino = sys.argv[1], sys.argv[2]
    os.makedirs(destino, exist_ok=True)
    p = preparar(ruta)
    cx, cy = p["centro"]

    # Lienzo común de logo, destello y respiro. El logo va tal cual.
    logo = np.dstack([np.round(p["color"]), np.round(p["alfa"] * 255)]).astype(np.uint8)
    destello = capa_destello(p)
    respiro = capa_respiro(p)
    lx0, ly0, lx1, ly1 = unir([caja_alfa(logo), caja_alfa(destello), caja_alfa(respiro)])
    for nombre, capa in (("logo", logo), ("destello", destello), ("respiro", respiro)):
        guardar(np.ascontiguousarray(capa[ly0:ly1, lx0:lx1]), os.path.join(destino, nombre + ".png"))

    cuadros = cuadros_luz(p)
    ux0, uy0, ux1, uy1 = unir([caja_alfa(c) for c in cuadros])
    for i, c in enumerate(cuadros):
        guardar(np.ascontiguousarray(c[uy0:uy1, ux0:ux1]), os.path.join(destino, f"luz-{i}.png"))

    guardar(capa_aura(p), os.path.join(destino, "aura.png"))
    guardar(capa_onda(p), os.path.join(destino, "onda.png"))
    c, cd = campo()
    guardar(c, os.path.join(destino, "campo.png"))
    guardar(cd, os.path.join(destino, "campo-destello.png"))
    pt, pop = puntos()
    guardar(pt, os.path.join(destino, "punto.png"))
    guardar(pop, os.path.join(destino, "pop.png"))
    cursor = np.zeros((26, 2, 4), np.uint8)
    cursor[...] = [0, 212, 255, 230]
    guardar(cursor, os.path.join(destino, "cursor.png"))

    # Los valores que el tema necesita, en el bloque marcado del script.
    curva = curva_destello()
    valores = [
        "LIENZO_X = %g; LIENZO_Y = %g;" % (lx0 - cx, ly0 - cy),
        "LUZ_X = %g; LUZ_Y = %g;" % (ux0 - cx, uy0 - cy),
        "CUADROS = %d;" % len(cuadros),
        "P_X = %g; P_Y = %g;" % ((P_REL[0] - 0.5) * p["w"], (P_REL[1] - 0.5) * p["h"]),
        "R_ONDA = %g;" % R_ONDA,
    ]
    # Todos los tics: un elemento sin valor no es 0 para Plymouth (es NAN).
    sentencias = ["curva[%d] = %g;" % (i, v) for i, v in enumerate(curva)]
    valores += [" ".join(sentencias[i:i + 6]) for i in range(0, len(sentencias), 6)]
    plantilla = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pulso-prueba.script")
    with open(plantilla, encoding="utf-8") as f:
        texto = f.read()
    texto, n = re.subn(r"(# --- generar\.py: desde aquí[^\n]*\n).*?(# --- generar\.py: hasta aquí)",
                       lambda mo: mo.group(1) + "\n".join(valores) + "\n" + mo.group(2), texto, flags=re.S)
    if n != 1:
        sys.exit("generar.py: no está el bloque marcado en pulso-prueba.script")
    with open(os.path.join(destino, "pulso-prueba.script"), "w", encoding="utf-8") as f:
        f.write(texto)
    total = sum(os.path.getsize(os.path.join(destino, a)) for a in os.listdir(destino))
    print("generar.py: %d archivos, %d KiB; lienzo %dx%d, luz %dx%d x %d cuadros" % (
        len(os.listdir(destino)), total // 1024, lx1 - lx0, ly1 - ly0, ux1 - ux0, uy1 - uy0, len(cuadros)))


if __name__ == "__main__":
    main()
