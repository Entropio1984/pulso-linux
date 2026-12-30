"""La máquina virtual de las pruebas: QEMU visto desde afuera.

Lo usan f1-4-qemu.py (el sistema instalado), f1-7-qemu.py (la ISO) y
../fase0/f0-14-qemu.py. Aquí está cómo se habla con QEMU: la consola serie,
las capturas, el teclado y el firmware. Lo que se ve en cada captura lo
decide pantalla.py.
"""
import codecs
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time

import numpy as np
from PIL import Image, ImageOps

import pantalla

OVMF = {
    64: (["/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_CODE.fd",
          "/usr/share/edk2/x64/OVMF_CODE.4m.fd"],
         ["/usr/share/OVMF/OVMF_VARS_4M.fd", "/usr/share/OVMF/OVMF_VARS.fd",
          "/usr/share/edk2/x64/OVMF_VARS.4m.fd"]),
    32: (["/usr/share/OVMF/OVMF32_CODE_4M.fd", "/usr/share/OVMF/OVMF32_CODE_4M.secboot.fd"],
         ["/usr/share/OVMF/OVMF32_VARS_4M.fd"]),
}


def hay_kvm():
    return os.access("/dev/kvm", os.R_OK | os.W_OK)


def procesador(kvm):
    return ["-accel", "kvm" if kvm else "tcg", "-cpu", "host" if kvm else "max"]


def uefi(tmp, bits=64):
    """Las opciones para arrancar con UEFI, con sus variables en TMP."""
    codigo, variables = (next((r for r in rutas if os.path.exists(r)), None) for rutas in OVMF[bits])
    if not codigo or not variables:
        sys.exit(f"falta OVMF para arrancar en UEFI de {bits} bits")
    copia = os.path.join(tmp, "OVMF_VARS.fd")
    shutil.copy(variables, copia)
    return ["-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={codigo}",
            "-drive", f"if=pflash,format=raw,unit=1,file={copia}"]


def limpio(texto):
    """Sin los códigos de pantalla: el firmware UEFI escribe en los dos puertos."""
    return re.sub(r"\x1b\[[0-9;=?]*[A-Za-z]", "", texto)


def leer(captura):
    """Lo que está escrito en una captura en grises, o en su archivo, con
    tesseract. Alcanza para buscar una frase; los acentos a veces los cambia
    por otra letra.

    Con un hilo: tarda medio segundo. Con los cuatro que usa de fábrica y
    varias pruebas a la vez, los hilos se estorban, una lectura tarda
    minutos y las máquinas virtuales se quedan sin procesador."""
    if isinstance(captura, str):
        with Image.open(captura) as im:
            return leer(im.convert("L"))
    with tempfile.NamedTemporaryFile(suffix=".png") as f:
        gris = ImageOps.invert(captura)
        gris.resize((gris.width * 3, gris.height * 3), Image.LANCZOS).save(f.name)
        return subprocess.run(["tesseract", f.name, "-", "--psm", "6"], capture_output=True, text=True,
                              check=True, env={**os.environ, "OMP_THREAD_LIMIT": "1"}).stdout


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

    def animacion(self, cuadros, lento, vacia):
        """Revisa lo que se vio desde la animación hasta que hubo otra cosa: la
        pantalla de inicio o el escritorio. VACIA: cuántos segundos puede
        estar en negro o sin el logo, con KVM."""
        self.anotar("DATO", f"lo que se vio, en segundos: {cuadros.tramos()}")
        cierre = cuadros.cierre("otro") if cuadros.animacion() else None
        cuadros.hoja(os.path.join(self.carpeta, "transicion.png"), cierre[0] if cierre else len(cuadros.lista))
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
