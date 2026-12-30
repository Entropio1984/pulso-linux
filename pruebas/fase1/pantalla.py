"""Qué se ve en la pantalla mientras arranca un equipo con pulso-plymouth.

Lo usan F1-4 (f1-4-qemu.py), F1-7 (f1-7-qemu.py) y F1-9, que va dentro de
f1-10-qemu.py. Sacan una captura tras otra desde afuera; aquí se
decide qué es cada una, se miden los tramos y se arma la hoja para mirarlos.
"""
import time

import numpy as np
from PIL import Image, ImageDraw

INTERVALO = 0.35          # segundos entre una captura y la siguiente
ANIMACION = ("plymouth", "luks")


def clasificar(a):
    """(clase, entera) de una captura (alto, ancho, RGB):

    menu       el menú de arranque (GRUB con el tema de Pulso)
    plymouth   la animación, o su logo quieto mientras se abre el escritorio
    luks       la animación con el campo de la clave
    azul       solo el color del fondo: lo que deja pulso-plymouth al
               cerrarse, hasta que se dibuja la pantalla de inicio
    lightdm    la pantalla de inicio de F1-9, que lleva el fondo #2563EB
    texto      una consola
    negro
    otro       lo demás: un escritorio, por ejemplo

    ENTERA dice si la animación pintó su fondo en toda la pantalla. Con el
    kernel 6.12, el tema de la fase 0 lo pintaba solo detrás de los dibujos
    y lo demás quedaba negro.
    """
    s = a[::4, ::4].astype(np.int16)
    r, g, b = s[..., 0], s[..., 1], s[..., 2]
    if ((abs(r - 37) <= 30) & (abs(g - 99) <= 35) & (abs(b - 235) <= 35)).mean() > 0.30:
        return "lightdm", True
    if menu_visible(a):
        return "menu", True
    fondo = (abs(r - 7) <= 10) & (abs(g - 11) <= 10) & (abs(b - 26) <= 12)
    negro = (r < 12) & (g < 12) & (b < 12)
    entera = bool(fondo.mean() > 0.80)
    if (fondo | negro).mean() > 0.80 and linea_visible(a):
        return ("luks" if campo_visible(a) else "plymouth"), entera
    if entera:
        return "azul", True
    if negro.mean() > 0.80 and fondo[-5:].mean() < 0.60:   # sin la barra de XFCE
        # Basta una línea de texto (un "login:", unos 100 puntos encendidos a
        # lo ancho) para que sea la consola. El cursor del ratón de X, más
        # chico, no cuenta.
        claro = (a > 100).all(axis=2)
        if int(claro.sum()) >= 80:
            columnas = np.nonzero(claro.any(axis=0))[0]
            if columnas[-1] - columnas[0] >= 40:
                return "texto", True
        return "negro", True
    return "otro", True


def menu_visible(a):
    """La entrada elegida: una barra #2563EB, de la mitad del ancho."""
    r, g, b = (a[..., i].astype(np.int16) for i in range(3))
    barra = (abs(r - 37) <= 12) & (abs(g - 99) <= 12) & (abs(b - 235) <= 12)
    return int((barra.mean(axis=1) > 0.40).sum()) >= 10


def linea_visible(a):
    """La línea de pulso del logo (cian), en la franja del medio."""
    h, w = a.shape[:2]
    z = a[int(h * 0.30):int(h * 0.60), int(w * 0.25):int(w * 0.75)].astype(np.int16)
    cian = (z[..., 2] > 120) & (z[..., 1] > 80) & (z[..., 0] < 100)
    return int(cian.sum()) > 200


def _campo(a):
    """La franja donde va el campo de la clave."""
    h = a.shape[0]
    return a[int(h * 0.62):int(h * 0.85)].astype(np.int16)


def campo_visible(a):
    z = _campo(a)
    cian = (z[..., 1] > 150) & (z[..., 2] > 200) & (z[..., 0] < 100)
    return int(cian.sum()) > 150


def contar_puntos(a):
    """Puntos blancos en la fila del centro del campo de la clave."""
    z = _campo(a)
    aro = (z[..., 2] > 200) & (z[..., 0] < 140)
    filas = np.nonzero(aro.any(axis=1))[0]
    if len(filas) == 0:
        return -1
    fila = z[(filas[0] + filas[-1]) // 2]
    claro = (fila[:, 0] > 170) & (fila[:, 1] > 200) & (fila[:, 2] > 200)
    n, largo = 0, 0
    for v in list(claro) + [False]:
        if v:
            largo += 1
        else:
            if largo >= 3:
                n += 1
            largo = 0
    return n


class Cuadros:
    """Las capturas de un arranque, en orden."""

    def __init__(self):
        self.t0 = time.time()
        self.lista = []          # (segundos, clase, entera, miniatura)
        self.textos = []         # las consolas que se vieron, para leerlas

    def agregar(self, a):
        clase, entera = clasificar(a)
        imagen = Image.fromarray(a)
        self.lista.append((time.time() - self.t0, clase, entera, imagen.resize((256, 192))))
        if clase == "texto":
            self.textos.append(imagen.convert("L"))
        return clase

    def clases(self):
        return [c[1] for c in self.lista]

    def animacion(self):
        """El primer y el último cuadro de la animación, o None."""
        son = [i for i, c in enumerate(self.lista) if c[1] in ANIMACION]
        return (son[0], son[-1]) if son else None

    def a_medias(self, desde=1.5):
        """(cuántos, de cuántos) cuadros de la animación no tienen el fondo
        entero, sin contar los primeros DESDE segundos: el tema lo pinta
        otra vez en el primer medio segundo, por si se perdió. Tampoco cuenta
        el primero cada vez que aparece el logo, que puede haber salido a
        medio dibujar: un fondo que falta sigue faltando en los de después."""
        primero, ultimo = self.animacion()
        son = [c for antes, c in zip(self.lista, self.lista[1:])
               if antes[1] in ANIMACION and c[1] in ANIMACION and c[0] - self.lista[primero][0] > desde]
        son = son or [self.lista[ultimo]]
        return sum(1 for c in son if not c[2]), len(son)

    def cierre(self, inicio):
        """(cuadro, {clase: segundos}): el primero con la pantalla de inicio,
        que es de la clase INICIO, y lo que se vio, además del logo, desde
        que empezó la animación hasta él. El logo se ve dos veces: en la
        animación y, quieto, mientras se abre el escritorio de Pulso. None
        si no llegó."""
        primero, ultimo = self.animacion()
        duran = {}
        for i in range(primero, len(self.lista)):
            clase = self.lista[i][1]
            if i > ultimo and clase == inicio:
                return i, duran
            if clase not in ANIMACION and i + 1 < len(self.lista):
                duran[clase] = duran.get(clase, 0) + self.lista[i + 1][0] - self.lista[i][0]
        return None

    def tramos(self):
        """Todo el arranque en un renglón, para el registro."""
        partes = []
        for t, clase, entera, _ in self.lista:
            nombre = clase if entera else clase + " a medias"
            if partes and partes[-1][0] == nombre:
                partes[-1][2] = t
            else:
                partes.append([nombre, t, t])
        return "; ".join(f"{n} {a:.1f}-{b:.1f}" for n, a, b in partes)

    def hoja(self, ruta, fin):
        """Los cuadros que importan, juntos en una imagen: desde que empieza la
        animación hasta FIN, el primero y el último de cada tramo."""
        clases = self.clases()
        desde = self.animacion()[0] if self.animacion() else 0
        indices = [i for i in range(desde, min(fin + 2, len(clases)))
                   if i in (desde, len(clases) - 1) or clases[i] != clases[i - 1] or clases[i] != clases[i + 1]][-16:]
        if not indices:
            return
        columnas = 4
        hoja = Image.new("RGB", (columnas * 260, (len(indices) + columnas - 1) // columnas * 214), (40, 40, 40))
        d = ImageDraw.Draw(hoja)
        for j, i in enumerate(indices):
            t, clase, entera, mini = self.lista[i]
            x, y = (j % columnas) * 260 + 2, (j // columnas) * 214 + 2
            hoja.paste(mini, (x, y))
            d.text((x + 2, y + 194), f"{t:5.1f} s  {clase}{'' if entera else ' a medias'}", fill=(255, 255, 255))
        hoja.save(ruta, quality=75)
