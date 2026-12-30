"""La máquina virtual de las pruebas: QEMU visto desde afuera.

Lo usan f1-4-qemu.py (el escritorio), f1-7-qemu.py (la ISO), f1-10-qemu.py
(el instalador) y ../fase0/f0-14-qemu.py. Aquí está cómo se habla con QEMU:
la consola serie, las capturas, el teclado, el puntero y el firmware. Lo que
se ve en cada captura lo decide pantalla.py.
"""
import codecs
import difflib
import io
import json
import os
import re
import shlex
import shutil
import socket
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
import unicodedata

import numpy as np
from PIL import Image, ImageChops, ImageFilter, ImageOps

import pantalla

OVMF = {
    64: (["/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_CODE.fd",
          "/usr/share/edk2/x64/OVMF_CODE.4m.fd"],
         ["/usr/share/OVMF/OVMF_VARS_4M.fd", "/usr/share/OVMF/OVMF_VARS.fd",
          "/usr/share/edk2/x64/OVMF_VARS.4m.fd"]),
    32: (["/usr/share/OVMF/OVMF32_CODE_4M.fd", "/usr/share/OVMF/OVMF32_CODE_4M.secboot.fd"],
         ["/usr/share/OVMF/OVMF32_VARS_4M.fd"]),
}


AMPLIAR = 3        # cuánto se agranda una captura para leerla
PARECIDO = 0.85    # cuánto se parece lo leído a lo que se busca, de 0 a 1
# Los límites, en segundos y con KVM. Sin KVM se multiplican por LENTO.
MENU = 60          # el menú, desde que se enciende el equipo
VACIA = 4.0        # la pantalla sin el logo: lo que tarda en abrirse Xorg
LENTO = 6
# La "/" en cada teclado.
BARRA = {"es": ("shift", "7"), "en": "slash", "pt": "ro"}


def hay_kvm():
    return os.access("/dev/kvm", os.R_OK | os.W_OK)


def procesador(kvm):
    return ["-accel", "kvm" if kvm else "tcg", "-cpu", "host" if kvm else "max"]


def uefi(tmp, bits=64):
    """Las opciones para arrancar con UEFI. Sus variables quedan en TMP: las
    que anota un arranque las ve el siguiente."""
    codigo, variables = (next((r for r in rutas if os.path.exists(r)), None) for rutas in OVMF[bits])
    if not codigo or not variables:
        sys.exit(f"falta OVMF para arrancar en UEFI de {bits} bits")
    copia = os.path.join(tmp, "OVMF_VARS.fd")
    if not os.path.exists(copia):
        shutil.copy(variables, copia)
    return ["-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={codigo}",
            "-drive", f"if=pflash,format=raw,unit=1,file={copia}"]


def memoria_usb(archivo):
    """ARCHIVO, en una memoria USB que es lo primero que se arranca. Lo que se
    escriba en ella se pierde. Necesita un puerto USB (qemu-xhci)."""
    return ["-drive", f"if=none,id=usb,format=raw,snapshot=on,file={archivo}",
            "-device", "usb-storage,id=memoria,drive=usb,removable=on,bootindex=1"]


def limpio(texto):
    """Sin los códigos de pantalla: el firmware UEFI escribe en los dos puertos."""
    return re.sub(r"\x1b\[[0-9;=?]*[A-Za-z]", "", texto)


def _tesseract(imagen, *opciones):
    """Pasa por tesseract una imagen con letras oscuras sobre claro.

    Con un hilo: tarda medio segundo. Con los cuatro que usa de fábrica y
    varias pruebas a la vez, los hilos se estorban, una lectura tarda
    minutos y las máquinas virtuales se quedan sin procesador."""
    with tempfile.NamedTemporaryFile(suffix=".png") as f:
        imagen.resize((imagen.width * AMPLIAR, imagen.height * AMPLIAR), Image.LANCZOS).save(f.name)
        return subprocess.run(["tesseract", f.name, "-", *opciones], capture_output=True, text=True,
                              check=True, env={**os.environ, "OMP_THREAD_LIMIT": "1"}).stdout


def _abrir(captura):
    """En grises. CAPTURA es una imagen o su archivo."""
    if isinstance(captura, str):
        with Image.open(captura) as im:
            return im.convert("L")
    return captura.convert("L")


def leer(captura):
    """Lo que está escrito en una captura de fondo oscuro. Alcanza para buscar
    una frase; los acentos a veces los cambia por otra letra."""
    return _tesseract(ImageOps.invert(_abrir(captura)), "--psm", "6")


def sencillo(texto):
    """Sin mayúsculas, acentos ni signos: así se comparan las frases."""
    sin = unicodedata.normalize("NFKD", texto.lower())
    return " ".join("".join(c if c.isalnum() else " " for c in sin if not unicodedata.combining(c)).split())


def renglones(captura, iconos=False):
    """Lo que está escrito en una ventana: una lista de renglones, y cada uno
    una lista de palabras (texto, x0, y0, x1, y1), en puntos de la pantalla.

    A tesseract le llegan solo los trazos finos más claros que su fondo. Si
    no, lo escrito en un botón de color se pierde. Los nombres de los ICONOS
    van sobre el fondo del escritorio, que está lleno de trazos: ahí le llega
    solo lo blanco. Son dos o tres palabras sueltas, y a veces se salta una:
    las lee de varias maneras, y sale todo lo que encontró."""
    gris = _abrir(captura)
    fondo = gris.filter(ImageFilter.MinFilter(9)).filter(ImageFilter.MaxFilter(9))
    maneras = [(ImageOps.invert(ImageOps.autocontrast(ImageChops.subtract(gris, fondo))), "11")]
    if iconos:
        rojo, verde, azul = captura.convert("RGB").split()
        blanco = ImageChops.invert(ImageChops.darker(rojo, ImageChops.darker(verde, azul)))
        maneras += [(blanco.point(lambda v: 0 if v < 145 else 255), "11"), (blanco, "11"), (blanco, "6")]
    grupos = {}
    for i, (imagen, modo) in enumerate(maneras):
        for fila in _tesseract(imagen, "--psm", modo, "tsv").splitlines()[1:]:
            c = fila.split("\t")
            if len(c) == 12 and sencillo(c[11]):
                x, y, ancho, alto = (int(v) / AMPLIAR for v in c[6:10])
                grupos.setdefault((i, *c[1:5]), []).append((sencillo(c[11]), x, y, x + ancho, y + alto))
    return list(grupos.values())


def donde(escrito, frase):
    """Dónde dice FRASE en lo que devolvió renglones(): los centros, de arriba
    hacia abajo. Si no está tal cual, donde dice algo muy parecido: tesseract
    cambia alguna letra ("contrasefa")."""
    buscada, iguales, parecidos = sencillo(frase), [], []
    n = len(buscada.split())
    for palabras in escrito:
        for i in range(len(palabras) - n + 1):
            tramo = palabras[i:i + n]
            dicho = " ".join(p[0] for p in tramo)
            if difflib.SequenceMatcher(None, dicho, buscada).ratio() >= PARECIDO:
                x0, y0, x1, y1 = zip(*(p[1:] for p in tramo))
                (iguales if dicho == buscada else parecidos).append(
                    ((min(x0) + max(x1)) / 2, (min(y0) + max(y1)) / 2))
    return sorted(iguales or parecidos, key=lambda p: p[1])


def juntar(fotos, ruta, ancho=640, columnas=3):
    """Varias capturas en una sola imagen, para verlas de un vistazo."""
    chicas = []
    for f in fotos:
        with Image.open(f) as im:
            chicas.append(im.convert("RGB").resize((ancho, im.height * ancho // im.width), Image.LANCZOS))
    alto = max(c.height for c in chicas) + 8
    hoja = Image.new("RGB", (columnas * (ancho + 8), -(-len(chicas) // columnas) * alto), (40, 40, 40))
    for i, c in enumerate(chicas):
        hoja.paste(c, (i % columnas * (ancho + 8) + 4, i // columnas * alto + 4))
    hoja.save(ruta, quality=80)


def _conectar(ruta):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    for _ in range(100):
        try:
            s.connect(ruta)
            return s
        except OSError:
            time.sleep(0.2)
    raise RuntimeError(f"no se pudo conectar con QEMU ({os.path.basename(ruta)})")


class Serie:
    """Un puerto serie de QEMU por un socket UNIX, con registro completo.

    Un hilo lo lee todo el tiempo, aunque nadie espere nada. El firmware UEFI
    usa este puerto como una consola más: si nadie lo lee, a las trescientas
    letras QEMU deja de recibir, y el firmware espera un segundo por cada una
    que siga. Con Ventoy, eso era más de un minuto en negro antes del menú."""

    def __init__(self, ruta, registro):
        self.s = _conectar(ruta)
        self.buf = ""
        self.cerrado = False
        self.llego = threading.Condition()
        self.log = open(registro, "w", encoding="utf-8", errors="replace")
        threading.Thread(target=self._leer, daemon=True).start()

    def _leer(self):
        # Llega de a pocos bytes: una letra con acento puede venir partida en
        # dos lecturas.
        decodificar = codecs.getincrementaldecoder("utf-8")(errors="replace").decode
        while not self.cerrado:
            try:
                datos = self.s.recv(65536)
            except OSError:
                datos = b""
            with self.llego:
                texto = decodificar(datos)
                self.log.write(texto)
                self.log.flush()
                self.buf += texto
                self.cerrado = not datos
                self.llego.notify_all()

    def esperar(self, patron, segundos):
        """Espera una expresión regular; devuelve el texto hasta ella."""
        limite = time.time() + segundos
        rx = re.compile(patron)
        with self.llego:
            while not (m := rx.search(self.buf)):
                if self.cerrado:
                    raise EOFError("QEMU cerró la consola serie")
                if time.time() >= limite:
                    return None
                self.llego.wait(limite - time.time())
            antes, self.buf = self.buf[:m.end()], self.buf[m.end():]
            return antes

    def escribir(self, texto):
        self.s.sendall(texto.encode())

    def comando(self, orden, segundos=60):
        """Corre una orden en el shell de root y devuelve su salida."""
        marca = f"PULSO{int(time.time() * 1000) % 100000000}"
        with self.llego:
            self.buf = ""
        # Las comillas hacen que el eco de la orden no contenga la marca
        # tal como la imprime el shell.
        self.escribir(f'echo "{marca}""A"; {orden}; echo "{marca}""Z"\n')
        if self.esperar(re.escape(marca) + r"A\r?\n", segundos) is None:
            return None
        salida = self.esperar(re.escape(marca) + r"Z", segundos)
        if salida is None:
            return None
        return salida[: -len(marca) - 1].strip()


class Qmp:
    """Las órdenes a QEMU: capturas, teclado y desconectar aparatos."""

    def __init__(self, ruta):
        self.s = _conectar(ruta)
        self.f = self.s.makefile("rw")
        self.f.readline()  # saludo
        self.orden("qmp_capabilities")

    def orden(self, nombre, **args):
        self.f.write(json.dumps({"execute": nombre, "arguments": args}) + "\n")
        self.f.flush()
        while True:
            r = json.loads(self.f.readline())
            if "return" in r or "error" in r:
                return r

    def captura(self, ruta):
        return self.orden("screendump", filename=ruta, format="png")

    def teclas(self, *juntas):
        self.orden("send-key", keys=[{"type": "qcode", "data": t} for t in juntas])

    def escribir(self, letras):
        """Una tecla por elemento; las que van juntas, en una tupla."""
        for tecla in letras:
            self.teclas(*((tecla,) if isinstance(tecla, str) else tecla))
            time.sleep(0.05)

    def puntero(self, x, y):
        """Lo lleva a un lugar de la pantalla: X e Y van de 0 a 1. Necesita
        una tableta (usb-tablet)."""
        self.orden("input-send-event", events=[
            {"type": "abs", "data": {"axis": eje, "value": int(v * 32767)}} for eje, v in (("x", x), ("y", y))])

    def boton(self):
        for abajo in (True, False):
            self.orden("input-send-event", events=[{"type": "btn", "data": {"down": abajo, "button": "left"}}])
            time.sleep(0.03)


class Mirar(threading.Thread):
    """Saca una captura tras otra, por su propia conexión con QEMU."""

    def __init__(self, ruta, archivo):
        super().__init__(daemon=True)
        self.qmp = Qmp(ruta)
        self.archivo = archivo
        self.cuadros = pantalla.Cuadros()
        self.alcanza = threading.Event()

    def run(self):
        while not self.alcanza.wait(pantalla.INTERVALO):
            try:
                if "return" in self.qmp.orden("screendump", filename=self.archivo):
                    with Image.open(self.archivo) as im:
                        self.cuadros.agregar(np.asarray(im.convert("RGB")))
            except (OSError, ValueError):
                return  # QEMU se cerró

    def esperar(self, segundos, clase, despues_de=(), seguido=0, desde=0):
        """Espera una pantalla de CLASE que dure SEGUIDO segundos. Con
        DESPUES_DE, tiene que venir después de una de esas otras. DESDE: el
        primer cuadro que cuenta."""
        limite = time.time() + segundos
        while time.time() < limite and self.is_alive():
            lista = self.cuadros.lista[desde:]
            if not despues_de or any(c[1] in despues_de for c in lista):
                n = len(lista)
                while n and lista[n - 1][1] == clase:
                    n -= 1
                if n < len(lista) and lista[-1][0] - lista[n][0] >= seguido:
                    return True
            time.sleep(0.1)
        return False

    def terminar(self):
        self.alcanza.set()
        self.join()


class Persona:
    """Alguien sentado frente al equipo: lee lo que dice la pantalla, lleva el
    puntero hasta ahí y hace clic. No sabe nada más que lo que se ve."""

    def __init__(self, qmp, foto, lento=1):
        self.qmp, self.foto, self.lento = qmp, foto, lento
        self.escrito, self.vista, self.veces = [], None, 0

    def leer(self, iconos=False):
        """Mira la pantalla, o solo los ICONOS del escritorio, que están a la
        izquierda."""
        self.qmp.captura(self.foto)
        with Image.open(self.foto) as im:
            self.alto, self.ancho = im.height, im.width
            self.escrito = renglones(im.crop((0, 0, int(im.width * 0.15), im.height)) if iconos else im, iconos)
            self.vista = np.asarray(im.convert("L").resize((320, 200)), dtype=np.int16)
        return " | ".join(" ".join(p[0] for p in r) for r in self.escrito)

    def esperar(self, frases, segundos, iconos=False):
        """Espera a que se lea alguna de las FRASES. Devuelve cuál, o None."""
        limite = time.time() + segundos * self.lento
        while True:
            self.leer(iconos)
            for f in frases:
                if donde(self.escrito, f):
                    return f
            if time.time() > limite:
                return None
            time.sleep(0.5)

    def clic(self, x, y, veces=1):
        self.qmp.puntero(x / self.ancho, y / self.alto)
        time.sleep(0.3)
        for _ in range(veces):
            self.qmp.boton()
        # Que no tape lo escrito.
        self.qmp.puntero(1, 0.4)

    def tocar(self, frase, hasta, segundos=30, veces=1, iconos=False):
        """Hace clic donde dice FRASE (lo que esté más abajo: ahí van los
        botones) y espera a leer HASTA. Si la pantalla sigue igual, el clic se
        perdió, por ejemplo porque el botón todavía no estaba listo, y prueba
        otra vez. Con los ICONOS prueba siempre otra vez: recién abierto, el
        escritorio cambia solo mientras termina de dibujarse."""
        self.veces, limite = 0, time.time() + segundos * self.lento
        while self.esperar([frase], (limite - time.time()) / self.lento, iconos):
            antes, self.veces = self.vista, self.veces + 1
            self.clic(*donde(self.escrito, frase)[-1], veces)
            if self.esperar([hasta], min(12 if iconos else 4, segundos)):
                return True
            # Se compara lo que se ve y no lo que se lee: tesseract cambia de
            # opinión sobre los íconos y el reloj.
            if not iconos and (abs(self.vista - antes) > 20).mean() > 0.05:
                return bool(self.esperar([hasta], (limite - time.time()) / self.lento))
            if time.time() > limite:
                break
        return False


def disco_del_agente(ruta, aparato, archivos, **variables):
    """Hace en RUTA un disco que se puede correr con sh, como "sudo sh
    /dev/vda": abre lo que trae después de su primer bloque y se lo pasa al
    último de ARCHIVOS, el agente. APARATO: cómo se va a llamar adentro."""
    aqui = os.path.dirname(os.path.abspath(__file__))
    paquete = io.BytesIO()
    with tarfile.open(fileobj=paquete, mode="w") as t:
        for nombre in archivos:
            t.add(os.path.join(aqui, nombre), os.path.basename(nombre))
    puestas = "".join(f"export {k}={shlex.quote(str(v))}\n" for k, v in variables.items())
    inicio = (f"export A=/tmp/prueba\n{puestas}mkdir -p $A\n"
              f"dd if={aparato} bs=4096 skip=1 status=none | tar -xf - -C $A\n"
              f"exec sh $A/{os.path.basename(archivos[-1])}\n").encode()
    with open(ruta, "wb") as f:
        f.write(inicio + b"\n" * (4096 - len(inicio)) + paquete.getvalue())


class Equipo:
    """Un equipo encendido, como lo ve quien lo usa: la pantalla, el teclado y,
    cuando lo abre, el agente de adentro.

    OPCIONES son las de QEMU que cambian en cada prueba, y TMP, dónde van los
    sockets. NOMBRE va delante del de cada captura, si se enciende varias
    veces en la misma prueba."""

    def __init__(self, opciones, tmp, resultado, kvm, nombre=""):
        self.resultado, self.nombre, self.lento = resultado, nombre, 1 if kvm else LENTO
        cmd = ["qemu-system-x86_64", "-machine", "q35", "-smp", "2", *procesador(kvm), "-display", "none", *opciones,
               "-chardev", f"socket,id=serie,path={tmp}/serie.sock,server=on,wait=on", "-serial", "chardev:serie",
               "-qmp", f"unix:{tmp}/qmp.sock,server=on,wait=off",
               "-qmp", f"unix:{tmp}/mirar.sock,server=on,wait=off", "-no-reboot"]
        print("QEMU:", " ".join(cmd), flush=True)
        self.qemu = subprocess.Popen(cmd, stdout=open(self.ruta("qemu.txt"), "w"), stderr=subprocess.STDOUT)
        try:
            self.serie = Serie(f"{tmp}/serie.sock", self.ruta("agente.log"))
            self.qmp = Qmp(f"{tmp}/qmp.sock")
            self.mirar = Mirar(f"{tmp}/mirar.sock", f"{tmp}/cuadro.ppm")
        except BaseException:
            self.cerrar()
            raise
        self.mirar.start()
        self.elegido = 0          # el cuadro en el que se eligió una entrada

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.cerrar()

    def cerrar(self):
        if self.qemu.poll() is None:
            self.qemu.kill()
            self.qemu.wait()

    def ruta(self, archivo):
        return os.path.join(self.resultado.carpeta, self.nombre + archivo)

    def captura(self, nombre):
        """Deja la foto de la pantalla en NOMBRE.png, y dice dónde quedó."""
        self.qmp.captura(self.ruta(nombre + ".png"))
        return self.ruta(nombre + ".png")

    def menu(self, *pasos):
        """Espera el menú de arranque, baja tantas veces como diga cada PASO y
        entra. Devuelve si apareció."""
        if not self.resultado.comprobar(self.mirar.esperar(MENU * self.lento, "menu", seguido=1),
                                        "aparece el menú de arranque"):
            self.resultado.anotar("DATO", f"lo que se vio, en segundos: {self.mirar.cuadros.tramos()}")
            self.captura("sin-menu")
            return False
        self.captura("menu")
        for paso in pasos:
            for _ in range(paso):
                self.qmp.teclas("down")
                time.sleep(0.3)
            self.captura("menu-elegido")
            self.qmp.teclas("ret")
            time.sleep(1)
        self.elegido = len(self.mirar.cuadros.lista)
        return True

    def arranca(self, que, segundos, animacion=True):
        """Espera QUE, lo primero que se ve después de la animación, y revisa lo
        que se vio hasta ahí. Sin controlador en una BIOS no hay dónde
        dibujarla (ANIMACION): se ve la consola, y tiene que avisar."""
        llego = self.mirar.esperar(segundos * self.lento, "otro",
                                   pantalla.ANIMACION if animacion else ("texto", "negro"),
                                   seguido=3, desde=self.elegido)
        self.captura("primera-vista")
        self.mirar.terminar()
        cuadros = self.mirar.cuadros
        if animacion:
            self.resultado.animacion(cuadros, self.lento, VACIA, self.nombre)
        else:
            self.resultado.anotar("DATO", f"lo que se vio, en segundos: {cuadros.tramos()}")
            aviso = next((c for c in cuadros.textos if "puede tardar un par de minutos" in leer(c)), None)
            if self.resultado.comprobar(aviso is not None, "mientras tanto, la consola avisa que está arrancando"):
                aviso.save(self.ruta("aviso.png"))
        return self.resultado.comprobar(llego, f"aparece {que}")

    def abrir_agente(self, idioma, aparato, cuenta, clave, pide_clave=False):
        """Entra a la consola 2 como cualquiera y corre el disco del agente. Si
        algo se escribió antes de tiempo, volver a empezar no molesta. CLAVE
        es una lista de teclas, y PIDE_CLAVE, si sudo también la pide."""
        barra = BARRA[idioma]
        orden = [*"sudo", "spc", *"sh", "spc", barra, *"dev", barra, *aparato, "ret"]
        for intento in range(1, 4):
            self.qmp.teclas("ctrl", "alt", "f2")
            time.sleep(2)
            for renglon in ([*cuenta, "ret"], [*clave, "ret"], orden, *([[*clave, "ret"]] if pide_clave else [])):
                self.qmp.escribir(renglon)
                time.sleep(2 if self.lento == 1 else 6)
            if self.serie.esperar("INICIO", 15 * self.lento):
                return self.resultado.comprobar(True, f"se entra a la consola con esa cuenta (intento {intento})")
            self.captura(f"consola-{intento}")
        return self.resultado.comprobar(False, "se entra a la consola con esa cuenta")

    def escuchar(self, paciencia, pedidos=()):
        """Atiende al agente hasta que el equipo se apaga. PACIENCIA y PEDIDOS,
        como en escuchar()."""
        if escuchar(self.serie, self.qmp, self.resultado, paciencia * self.lento, dict(pedidos)):
            apagarse(self.qemu, self.resultado, 60 * (1 if self.lento == 1 else 3))


class Resultado:
    """Lo que va dando la prueba: a la pantalla, a resultado.txt y, si algo no
    pasa, como error de GitHub."""

    def __init__(self, prueba, caso, carpeta):
        self.prueba, self.caso, self.carpeta = prueba, caso, carpeta
        self.archivo = open(os.path.join(carpeta, "resultado.txt"), "w", encoding="utf-8")
        self.fallas = 0

    def anotar(self, estado, texto):
        linea = f"{estado}: [{self.caso}] {texto}"
        print(linea, flush=True)
        self.archivo.write(linea + "\n")
        self.archivo.flush()
        if estado == "NO PASA":
            self.fallas += 1
            print(f"::error title={self.prueba} {self.caso}::{texto}", flush=True)

    def comprobar(self, bien, texto):
        self.anotar("PASA" if bien else "NO PASA", texto)
        return bien

    def animacion(self, cuadros, lento, vacia, nombre=""):
        """Revisa lo que se vio desde la animación hasta que hubo otra cosa: la
        pantalla de inicio o el escritorio. VACIA: cuántos segundos puede
        estar en negro o sin el logo, con KVM."""
        self.anotar("DATO", f"lo que se vio, en segundos: {cuadros.tramos()}")
        cierre = cuadros.cierre("otro") if cuadros.animacion() else None
        cuadros.hoja(os.path.join(self.carpeta, nombre + "transicion.png"), cierre[0] if cierre else len(cuadros.lista))
        if not cierre:
            self.anotar("NO PASA", "no se vio la animación, o después de ella algo más")
            return
        malos, todos = cuadros.a_medias()
        self.comprobar(not malos, f"el fondo de la animación, entero en {todos - malos} de {todos} cuadros")
        detalle = ", ".join(f"{k} {v:.1f} s" for k, v in cierre[1].items()) or "nada"
        self.comprobar("texto" not in cierre[1] and sum(cierre[1].values()) <= vacia * lento,
                       f"hasta el escritorio no aparece la consola ni queda la pantalla vacía (sin el logo: {detalle})")


def escuchar(agente, qmp, resultado, paciencia, pedidos):
    """Hace lo que pide el agente de adentro (comun.sh) hasta que dice FIN.
    PEDIDOS: qué hacer con las palabras propias de cada prueba. PACIENCIA: los
    segundos que puede pasar callado. Devuelve si llegó al final."""
    while True:
        renglon = agente.esperar(r"\n", paciencia)
        if renglon is None:
            qmp.captura(os.path.join(resultado.carpeta, "atascado.png"))
            resultado.anotar("NO PASA", f"{paciencia} s sin noticias del sistema")
            return False
        renglon = limpio(renglon).strip()
        pedido, _, texto = renglon.partition(" ")
        if pedido == "FIN":
            return True
        if pedido in ("PASA", "NO-PASA", "DATO"):
            resultado.anotar(pedido.replace("-", " "), texto)
        elif pedido in pedidos:
            pedidos[pedido](texto)
        elif pedido == "CAPTURA":
            qmp.captura(os.path.join(resultado.carpeta, texto + ".png"))
        elif pedido == "ESCRIBIR":
            qmp.escribir([*texto, "ret"])
        elif pedido == "TECLAS":
            qmp.teclas(*texto.split("-"))
        elif pedido:
            print(renglon, flush=True)


def apagarse(qemu, resultado, segundos=60):
    """El equipo se tiene que apagar solo."""
    try:
        qemu.wait(segundos)
    except subprocess.TimeoutExpired:
        resultado.anotar("NO PASA", f"el equipo no se apagó en {segundos} s")
