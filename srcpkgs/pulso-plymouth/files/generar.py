#!/usr/bin/env python3
"""Dibuja las imágenes de la pantalla de arranque de Pulso Linux.

La animación es la que Julián aprobó el 20-12-2026: el isotipo sin tocar,
la luz que corre por la línea, el destello de la P con el aura de sus
colores y la onda; y el pedido de la clave del disco (campo con candado y
un punto por tecla, sin texto). Todo se dibuja para una pantalla de 1080
líneas y pulso.script lo lleva a la altura de cada una.

Plymouth pone cada imagen encima de lo que hay debajo; la vista previa, en
cambio, suma luz. Para que den lo mismo, cada capa de luz se guarda con el
alfa justo para que, puesta sobre lo que tiene debajo (el fondo, o el
fondo con el logo), sume esa luz. La opacidad la escala.

Cada imagen va recortada a lo que se ve. Plymouth las guarda enteras en la
memoria y repinta todo su rectángulo, también lo transparente: recortadas
ocupan la mitad y gastan mucho menos en un equipo viejo.

Imágenes:
- logo.png y logo-2x.png (esta, para pantallas de más de 1300 líneas).
- destello.png: la línea entera encendida y el logo más claro.
- respiro.png: la línea mientras se espera la clave.
- luz-0.png ... luz-N.png: la luz que corre por la línea, un cuadro cada
  1/25 s, cada uno con su lugar.
- aura.png: el resplandor con los colores del logo y el halo, detrás del
  logo, a un cuarto del tamaño (es todo desenfoque).
- onda.png: la onda elíptica, a la mitad; el tema la agranda.
- campo.png, campo-destello.png, punto.png, pop.png, cursor.png: el
  pedido de la clave.
- barra.png y barra-llena.png: un punto de cada color de la línea que
  muestra la copia a la memoria. El tema los estira.

Además completa pulso.script (al lado de este archivo) con los valores que
dependen del dibujo y lo deja en DESTINO. Y hace ESPERA, la imagen que pone
el escritorio mientras se abre: el logo quieto, en el mismo lugar.

Uso: python3 -I generar.py ISOTIPO DESTINO ESPERA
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
BARRA = np.array([22, 32, 63], np.float32)           # #16203F, la de GRUB
PUNTO = np.array([230, 247, 255], np.float32)

ANCHO_LOGO = 560          # a 1080 líneas; centro del logo al 45 % del alto
ESPERA = (2560, 1080)     # la más ancha que hay; a las demás les sobra a los lados
MARGEN = 340              # espacio para el aura y la onda
FPS = 25                  # los tics de pulso.script
CICLO = 3.0
T_SALIDA, T_LLEGADA = 0.30, 1.45      # el pulso recorre la línea
SUBIDA, BAJADA = 0.07, 0.38            # subida y caída del destello
APAGADO = 0.55                         # la estela se apaga al llegar
P_REL = (0.56, 0.46)                   # centro de la P, relativo al logo
R_ONDA = 1.65                          # radio de onda.png (va de 1.2 a 2.1)
VISIBLE = 2                            # alfa más bajo que se nota, de 255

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


def logo_doble(ruta):
    """El logo solo, al doble y recortado, y su esquina respecto del centro."""
    logo, _ = cargar(ruta)
    tam = (2 * ANCHO_LOGO, 2 * round(logo.height * ANCHO_LOGO / logo.width))
    if logo.size != tam:
        logo = logo.resize(tam, Image.LANCZOS)
    return recortar(np.asarray(logo), (tam[0] / 2, tam[1] / 2), 2)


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


def recortar(rgba, centro, escala=1):
    """La capa sin los bordes que no se ven, y dónde queda su esquina
    respecto del centro del logo, en puntos de una pantalla de 1080 líneas.
    None si no se ve nada."""
    ys, xs = np.nonzero(rgba[..., 3] >= VISIBLE)
    if len(xs) == 0:
        return None
    x0, y0, x1, y1 = xs.min(), ys.min(), xs.max() + 1, ys.max() + 1
    return (np.ascontiguousarray(rgba[y0:y1, x0:x1]),
            (x0 - centro[0]) / escala, (y0 - centro[1]) / escala)


def guardar(rgba, ruta):
    """Guarda el PNG. Donde la imagen es casi transparente, el color se
    redondea: puesta en pantalla cambia menos de medio punto de 255, y el
    archivo pesa un quinto menos (va en el initramfs de cada kernel)."""
    alfa = np.maximum(rgba[..., 3:4].astype(np.float32), 1)
    paso = 2 ** np.floor(np.log2(np.clip(255 / alfa, 1, 128)))
    color = np.floor(rgba[..., :3] / paso) * paso + np.where(paso > 1, paso / 2, 0)
    color = np.where(rgba[..., 3:4] > 0, np.clip(color, 0, 255), 0).astype(np.uint8)
    Image.fromarray(np.dstack([color, rgba[..., 3]]), "RGBA").save(ruta, optimize=True)


def cuadros_luz(p):
    """La estela en cada tic, desde el comienzo del ciclo hasta que llega a
    la P."""
    x = np.arange(p["rw"], dtype=np.float32)
    cuadros = []
    for tic in range(int(T_LLEGADA * FPS) + 1):
        avance = (tic / FPS - T_SALIDA) / (T_LLEGADA - T_SALIDA)
        cabeza = p["x_ini"] - 30 + (p["x_fin"] - p["x_ini"] + 40) * (
            0.15 * suave(avance) + 0.85 * np.clip(avance, 0, 1))
        d = cabeza - x
        estela = np.where(d >= 0, np.exp(-np.clip(d, 0, None) / 150.0), np.exp(-(d / 7.0) ** 2))
        punta = np.exp(-(d / 10.0) ** 2)
        luz = p["m"] * estela[None, :]
        calor = p["m"] * punta[None, :]
        cuadros.append(capa_sobre(p["reposo"], p["reposo"] + luz_de_linea(luz, calor)))
    return cuadros


def luz_de_aura(p):
    """La luz detrás del logo con el destello entero: el halo azul y cian y
    el aura con los colores del logo."""
    return (CIAN * 0.5 + AZUL * 0.5) * (p["halo"] * 0.30)[..., None] + p["aura"] * 1.25


def capa_destello(p):
    """Con el destello entero: el logo un 22 % más claro y la línea entera
    encendida. Va encima del logo, con el aura detrás. El aura sube y baja
    con el destello: a poco más de la mitad es como menos se aparta de la
    vista previa a lo largo de la bajada."""
    a = p["alfa"][..., None]
    detras = (FONDO + 0.6 * luz_de_aura(p)) * (1 - a)
    objetivo = detras + p["color"] * 1.22 * a + luz_de_linea(p["m"] * 0.85, np.zeros_like(p["m"]))
    return capa_sobre(detras + p["color"] * a, objetivo)


def capa_respiro(p):
    """La línea mientras se espera la clave, en lo más alto del respiro."""
    luz = CIAN * (desenfocar(p["m"] * 0.35, 18) * 0.9)[..., None]
    return capa_sobre(p["reposo"], p["reposo"] + luz)


def reducir(suma, n):
    """A un N-ésimo del tamaño, promediando."""
    h, w = suma.shape[0] // n * n, suma.shape[1] // n * n
    return suma[:h, :w].reshape(h // n, n, w // n, n, 3).mean(axis=(1, 3))


def capa_aura(p):
    """El aura, a un cuarto del tamaño. Va detrás del logo."""
    chico = reducir(luz_de_aura(p), 4)
    return capa_sobre(np.broadcast_to(FONDO, chico.shape), FONDO + chico)


def capa_onda(p):
    """La onda con radio R_ONDA (en mitades del logo), centrada, a la mitad
    del tamaño."""
    w, h = p["w"], p["h"]
    mx = int(math.ceil((R_ONDA + 0.08) * 0.25 * w)) * 2
    my = int(math.ceil((R_ONDA + 0.08) * 0.25 * h)) * 2
    yy, xx = np.mgrid[0:2 * my, 0:2 * mx].astype(np.float32) + 0.5
    dist = np.sqrt(((xx - mx) / (0.5 * w)) ** 2 + ((yy - my) / (0.5 * h)) ** 2)
    onda = np.exp(-((dist - R_ONDA) / 0.03) ** 2) * 0.28
    chico = reducir(CIAN * onda[..., None], 2)
    return capa_sobre(np.broadcast_to(FONDO, chico.shape), FONDO + chico)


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


def espera(logo):
    """El fondo con el logo. Llevada a la altura de una pantalla y recortada
    a los lados, el logo queda donde lo deja el tema."""
    capa, x, y = logo
    img = Image.new("RGB", ESPERA, tuple(int(v) for v in FONDO))
    capa = Image.fromarray(capa, "RGBA")
    img.paste(capa, (round(ESPERA[0] / 2 + x), round(ESPERA[1] * 0.45 + y)), capa)
    return img


def curva_destello():
    """Opacidad del destello en cada tic del ciclo: sube rápido, cae
    despacio y se apaga antes del ciclo siguiente."""
    valores = []
    for tic in range(int(CICLO * FPS)):
        t = tic / FPS
        if t < T_LLEGADA:
            f = 0.0
        elif t < T_LLEGADA + SUBIDA:
            f = float(suave((t - T_LLEGADA) / SUBIDA))
        else:
            f = math.exp(-(t - T_LLEGADA - SUBIDA) / BAJADA)
        f *= 1 - float(suave((t - 2.3) / 0.4))
        valores.append(round(f, 3) if f >= 0.01 else 0)
    return valores


def main():
    ruta, destino, archivo_espera = sys.argv[1:]
    os.makedirs(destino, exist_ok=True)
    p = preparar(ruta)
    valores = []

    def lugar(nombre, capa, archivo, escala=1, n=""):
        """Guarda la capa y anota su lugar en el script."""
        guardar(capa[0], os.path.join(destino, archivo))
        valores.append("%s_X%s = %g; %s_Y%s = %g;" % (nombre, n, capa[1] / escala, nombre, n, capa[2] / escala))

    logo = np.dstack([np.round(p["color"]), np.round(p["alfa"] * 255)]).astype(np.uint8)
    logo = recortar(logo, p["centro"])
    lugar("LOGO", logo, "logo.png")
    espera(logo).save(archivo_espera, optimize=True)
    lugar("DOBLE", logo_doble(ruta), "logo-2x.png")
    lugar("DESTELLO", recortar(capa_destello(p), p["centro"]), "destello.png")
    lugar("RESPIRO", recortar(capa_respiro(p), p["centro"]), "respiro.png")
    lugar("AURA", recortar(capa_aura(p), (p["centro"][0] / 4, p["centro"][1] / 4), 0.25), "aura.png")

    # Los primeros cuadros no tienen nada: la luz todavía no llegó a la línea.
    luces = [recortar(c, p["centro"]) for c in cuadros_luz(p)]
    primera = next(i for i, l in enumerate(luces) if l)
    valores.append("LUZ_TIC = %d; CUADROS = %d;" % (primera, len(luces) - primera))
    for i, l in enumerate(luces[primera:]):
        lugar("LUZ", l, "luz-%d.png" % i, n="[%d]" % i)

    guardar(capa_onda(p), os.path.join(destino, "onda.png"))
    valores.append("P_X = %g; P_Y = %g; R_ONDA = %g;" % ((P_REL[0] - 0.5) * p["w"], (P_REL[1] - 0.5) * p["h"], R_ONDA))
    c, cd = campo()
    guardar(c, os.path.join(destino, "campo.png"))
    guardar(cd, os.path.join(destino, "campo-destello.png"))
    pt, pop = puntos()
    guardar(pt, os.path.join(destino, "punto.png"))
    guardar(pop, os.path.join(destino, "pop.png"))
    cursor = np.zeros((26, 2, 4), np.uint8)
    cursor[...] = [0, 212, 255, 230]
    guardar(cursor, os.path.join(destino, "cursor.png"))
    for archivo, color in (("barra.png", BARRA), ("barra-llena.png", AZUL)):
        punto = np.concatenate([color, [255]]).astype(np.uint8)
        guardar(punto.reshape(1, 1, 4), os.path.join(destino, archivo))

    # Todos los tics: un elemento sin valor no es 0 para Plymouth (es NAN).
    sentencias = ["curva[%d] = %g;" % (i, v) for i, v in enumerate(curva_destello())]
    valores += [" ".join(sentencias[i:i + 6]) for i in range(0, len(sentencias), 6)]
    plantilla = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pulso.script")
    with open(plantilla, encoding="utf-8") as f:
        texto = f.read()
    texto, n = re.subn(r"(# --- generar\.py: desde aquí[^\n]*\n).*?(# --- generar\.py: hasta aquí)",
                       lambda mo: mo.group(1) + "\n".join(valores) + "\n" + mo.group(2), texto, flags=re.S)
    if n != 1:
        sys.exit("generar.py: no está el bloque marcado en pulso.script")
    with open(os.path.join(destino, "pulso.script"), "w", encoding="utf-8") as f:
        f.write(texto)
    archivos = [os.path.join(destino, a) for a in os.listdir(destino)]
    abiertas = sum(w * h * 4 for w, h in (Image.open(a).size for a in archivos if a.endswith(".png")))
    print("generar.py: %d archivos, %d KiB; abiertas, a 1080 líneas, %.1f MiB" % (
        len(archivos), sum(map(os.path.getsize, archivos)) // 1024, abiertas / 1048576))


if __name__ == "__main__":
    main()
