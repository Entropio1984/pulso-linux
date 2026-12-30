#!/usr/bin/env python3
"""Arranques del disco instalado en QEMU (fase 0, segunda parte) y la
pantalla de arranque de pulso-plymouth (F1-9).

Arranca el disco que dejó instalar.sh, primero con UEFI y después con
BIOS. En cada firmware, el agente del sistema instalado
(destino/agente.sh) lleva tres arranques: kernel principal, kernel de
respaldo una sola vez (grub-reboot) y vuelta al principal. Escribe en la
consola serie lo que ve (líneas "PULSO-PRUEBA ...") y este programa lo
junta en resultado.txt.

Además, desde afuera:
- Con LUKS, espera el campo de la clave que dibuja la animación, escribe
  la clave por el teclado (QMP send-key, con las posiciones del teclado
  latinoamericano: la clave lleva ñ y @), cuenta los puntos y da Enter
  (F0-11, F1-9).
- Saca capturas seguidas desde que arranca hasta que aparece LightDM y
  mira qué es cada una (../../fase1/pantalla.py): la animación se ve, con
  el fondo entero con los dos kernels, y después de ella no se asoma la
  consola (F1-9).

Uso: qemu-instalado.py --disco DISCO --esquema ext4|luks --salida DIR
                       [--maquina salida/instalacion/maquina.txt]
Necesita python3-pil y python3-numpy (en el runner, con apt).
"""
import argparse
import codecs
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import time

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "fase1"))
import pantalla  # noqa: E402

OVMF_CODIGO = ["/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_CODE.fd"]
OVMF_VARIABLES = ["/usr/share/OVMF/OVMF_VARS_4M.fd", "/usr/share/OVMF/OVMF_VARS.fd"]

# Las mismas que instalar.sh.
CLAVE = "pulso-ñ@2026"
RESPALDO = "pulso2026"

MAX_PUNTOS = 14           # los que dibuja el tema


def primero_que_exista(rutas):
    for r in rutas:
        if os.path.exists(r):
            return r
    return None


def teclas_latam(c):
    """Teclas (qcodes de QEMU, que nombran posiciones del teclado de EE. UU.)
    para escribir c con el mapa la-latin1."""
    if c.isascii() and (c.isdigit() or c.islower()):
        return [c]
    especiales = {"-": ["slash"], "ñ": ["semicolon"], "@": ["alt_r", "q"]}
    return especiales[c]


class Serie:
    """Consola serie de QEMU por un socket UNIX: registro completo y líneas."""

    def __init__(self, ruta, registro):
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        for _ in range(100):
            try:
                self.s.connect(ruta)
                break
            except OSError:
                time.sleep(0.2)
        else:
            raise RuntimeError("no se pudo conectar a la consola serie")
        self.s.settimeout(0.05)
        self.pendiente = ""
        # Una letra de dos bytes (la "ó") puede quedar partida entre dos
        # lecturas del socket.
        self.utf8 = codecs.getincrementaldecoder("utf-8")(errors="replace")
        self.registro = registro
        self.log = open(registro, "a", encoding="utf-8", errors="replace")

    def cola(self, n):
        """Las últimas n líneas de la consola serie, sin caracteres de control."""
        self.log.flush()
        with open(self.registro, encoding="utf-8", errors="replace") as f:
            lineas = f.read().replace("\r", "").split("\n")
        limpias = ["".join(c for c in x if c.isprintable()) for x in lineas]
        return [x for x in limpias if x.strip()][-n:]

    def lineas(self):
        try:
            datos = self.s.recv(65536)
        except socket.timeout:
            return []
        if not datos:
            raise EOFError("QEMU cerró la consola serie")
        texto = self.utf8.decode(datos)
        self.log.write(texto)
        self.log.flush()
        self.pendiente += texto.replace("\r", "")
        *completas, self.pendiente = self.pendiente.split("\n")
        return completas


class Qmp:
    def __init__(self, ruta):
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        for _ in range(100):
            try:
                self.s.connect(ruta)
                break
            except OSError:
                time.sleep(0.2)
        self.f = self.s.makefile("rw")
        self.eventos = []
        self.f.readline()  # saludo
        self.orden("qmp_capabilities")

    def orden(self, nombre, **args):
        self.f.write(json.dumps({"execute": nombre, "arguments": args}) + "\n")
        self.f.flush()
        while True:
            linea = self.f.readline()
            if not linea:
                raise EOFError("QEMU cerró QMP")
            r = json.loads(linea)
            if "event" in r:
                self.eventos.append(r["event"])
            elif "return" in r or "error" in r:
                return r

    def tecla(self, qcodes):
        self.orden("send-key", keys=[{"type": "qcode", "data": q} for q in qcodes], **{"hold-time": 80})


class Prueba:
    def __init__(self, a):
        self.a = a
        self.salida = a.salida
        self.resultado = open(os.path.join(a.salida, "resultado.txt"), "a", encoding="utf-8")
        self.fallas = 0
        self.maquina = None
        if a.maquina and os.path.exists(a.maquina):
            self.maquina = open(a.maquina, encoding="utf-8").read().strip()
        self.clave_ok = None      # None: no se probó; True/False
        self.usar_respaldo = False
        self.respaldo_anotado = False

    def anotar(self, estado, texto):
        linea = f"{estado}: {texto}"
        print(linea, flush=True)
        self.resultado.write(linea + "\n")
        self.resultado.flush()
        if estado == "NO PASA":
            self.fallas += 1
            print(f"::error title=Arranque {self.a.esquema}::{texto}", flush=True)
        elif estado == "AVISO":
            print(f"::warning title=Arranque {self.a.esquema}::{texto}", flush=True)

    # --- Un firmware: tres arranques que lleva el agente ------------------------
    def firmware(self, fw):
        tmp = os.path.abspath(os.path.join(self.salida, "tmp-" + fw))
        os.makedirs(tmp, exist_ok=True)
        serie_sock = os.path.join(tmp, "serie.sock")
        qmp_sock = os.path.join(tmp, "qmp.sock")
        kvm = os.access("/dev/kvm", os.R_OK | os.W_OK)
        cmd = ["qemu-system-x86_64", "-machine", "q35", "-m", "3072", "-smp", "2",
               "-accel", "kvm" if kvm else "tcg", "-cpu", "host" if kvm else "max",
               "-drive", f"file={self.a.disco},format=raw,if=virtio",
               "-vga", "std", "-display", "none",
               "-nic", "user,model=virtio-net-pci",
               "-chardev", f"socket,id=s0,path={serie_sock},server=on,wait=on",
               "-serial", "chardev:s0",
               "-qmp", f"unix:{qmp_sock},server=on,wait=off"]
        if fw == "uefi":
            codigo = primero_que_exista(OVMF_CODIGO)
            variables = primero_que_exista(OVMF_VARIABLES)
            if not codigo or not variables:
                self.anotar("NO PASA", "[uefi] no se encontró OVMF")
                return
            copia = os.path.join(tmp, "OVMF_VARS.fd")
            shutil.copy(variables, copia)
            cmd += ["-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={codigo}",
                    "-drive", f"if=pflash,format=raw,unit=1,file={copia}"]
        print(f"QEMU ({fw}):", " ".join(cmd), flush=True)
        qemu = subprocess.Popen(cmd, stdout=open(os.path.join(self.salida, f"qemu-{fw}.txt"), "w"),
                                stderr=subprocess.STDOUT)
        try:
            serie = Serie(serie_sock, os.path.join(self.salida, f"serie-{fw}.log"))
            qmp = Qmp(qmp_sock)
            self.arranques(fw, qemu, serie, qmp)
        except (RuntimeError, OSError) as e:
            self.anotar("NO PASA", f"[{fw}] la prueba se cortó: {e}")
        finally:
            try:
                qemu.wait(30)
            except subprocess.TimeoutExpired:
                qemu.kill()
                qemu.wait()
            shutil.rmtree(tmp, ignore_errors=True)

    def captura(self, qmp, nombre):
        ruta = os.path.abspath(os.path.join(self.salida, "tmp-captura.ppm"))
        r = qmp.orden("screendump", filename=ruta)
        if "error" in r:
            return None
        with Image.open(ruta) as im:
            a = np.asarray(im.convert("RGB"))
        if nombre:
            Image.fromarray(a).save(os.path.join(self.salida, nombre + ".png"))
        return a

    def arranques(self, fw, qemu, serie, qmp):
        limite_total = time.time() + 40 * 60
        apagado = False
        vistos = []
        b = Arranque(self, fw, 1)
        try:
            self.ciclo(fw, qemu, serie, qmp, b, limite_total, vistos)
        except (EOFError, ValueError, OSError):
            pass  # QEMU se cerró (apagado) o se cayó
        b = self.actual
        apagado = self.apagado
        b.cerrar()
        if vistos[:3] == [1, 2, 3] and apagado:
            self.anotar("PASA", f"[{fw}] los tres arranques del agente se completaron y apagó solo")
        else:
            self.anotar("NO PASA", f"[{fw}] arranques vistos: {vistos}; apagado: {'sí' if apagado else 'no'}")

    def ciclo(self, fw, qemu, serie, qmp, b, limite_total, vistos):
        self.actual = b
        self.apagado = False
        reinicio = None
        while time.time() < limite_total:
            if qemu.poll() is not None:
                break
            for linea in serie.lineas():
                i = linea.find("PULSO-PRUEBA ")
                if i < 0:
                    continue
                orden = linea[i + len("PULSO-PRUEBA "):].strip()
                if orden.startswith("INICIO"):
                    m = re.search(r"arranque=(\d+)", orden)
                    b.agente = int(m.group(1)) if m else None
                    b.inicio = time.time()
                    vistos.append(b.agente)
                    print(f"--- [{fw}] {orden}", flush=True)
                elif orden.startswith(("PASA ", "NO-PASA ", "DATO ")):
                    estado, _, texto = orden.partition(" ")
                    estado = {"NO-PASA": "NO PASA"}.get(estado, estado)
                    self.anotar(estado, texto)
                    m = re.search(r"machine-id: ([0-9a-f]{32})", texto)
                    if m and self.maquina:
                        if m.group(1) == self.maquina:
                            self.anotar("PASA", f"[{fw} {b.agente}] F0-3: el machine-id del sistema arrancado es el de la instalación")
                        else:
                            self.anotar("NO PASA", f"[{fw} {b.agente}] F0-3: el machine-id cambió ({m.group(1)}, se instaló {self.maquina})")
                    m = re.search(r"\] kernel: (\S+)$", texto)
                    if m:
                        b.kernel = m.group(1)
                elif orden.startswith("DIAG"):
                    # Marcas del initramfs y de la etapa 1 de runit
                    # (destino/dracut/99pulsoprueba, etapa1-diag-*.sh): dicen
                    # hasta dónde llegó un arranque que se traba.
                    print(f"--- [{fw} {b.agente or b.n}] {orden}", flush=True)
                elif orden.startswith("CAPTURA"):
                    nombre = orden.split()[1] if len(orden.split()) > 1 else f"inicio-{fw}"
                    self.captura(qmp, nombre)
                    b.mirando = False
                elif orden.startswith("REINICIO"):
                    print(f"--- [{fw}] el agente reinicia", flush=True)
                    reinicio = time.time()
                elif orden.startswith("APAGADO"):
                    self.apagado = True
            if b.mirando and time.time() - b.ultima >= pantalla.INTERVALO:
                b.ultima = time.time()
                a = self.captura(qmp, None)
                if a is not None:
                    b.cuadro(a, qmp)
            elif not b.mirando:
                qmp.orden("query-status")  # para recibir los eventos
                time.sleep(0.2)
            if "RESET" in qmp.eventos:
                qmp.eventos.clear()
                if b.inicio is None and time.time() - b.t0 < 5:
                    # Otro RESET del mismo reinicio (en BIOS llegaron dos
                    # con 60 ms de diferencia, corrida 50607633451): el
                    # arranque empieza de nuevo, sin juzgar el anterior.
                    print(f"--- [{fw}] otro RESET del mismo reinicio", flush=True)
                    b = Arranque(self, fw, b.n)
                else:
                    b.cerrar()
                    b = Arranque(self, fw, b.n + 1)
                self.actual = b
                reinicio = None
            if reinicio and time.time() - reinicio > 180:
                self.captura(qmp, f"atascado-reinicio-{fw}-{b.n}")
                self.anotar("NO PASA", f"[{fw}] el agente pidió reiniciar y en 3 minutos no reinició")
                break
            if time.time() - b.t0 > 420 and b.inicio is None:
                self.captura(qmp, f"atascado-{fw}-{b.n}")
                self.anotar("NO PASA", f"[{fw}] el arranque {b.n} no llegó al agente en 7 minutos")
                # Lo último de la consola serie (los mensajes del kernel y
                # las marcas DIAG): sin esto no se sabe dónde se trabó.
                print(f"::group::[{fw} {b.n}] consola serie, últimas líneas", flush=True)
                for x in serie.cola(80):
                    print(x[:400], flush=True)
                print("::endgroup::", flush=True)
                break


class Arranque:
    """Un arranque: capturas seguidas hasta LightDM y, con LUKS, la clave."""

    def __init__(self, prueba, fw, n):
        self.p = prueba
        self.fw = fw
        self.n = n
        self.t0 = time.time()
        self.ultima = 0.0
        self.mirando = True
        self.cuadros = pantalla.Cuadros()
        self.agente = None
        self.inicio = None
        self.kernel = "?"
        self.luks = "esperando" if prueba.a.esquema == "luks" else "no"
        self.intentos = 0
        self.t_enter = 0.0
        self.oculto = False
        self.cerrado = False

    def etiqueta(self):
        return f"[{self.fw} {self.agente or self.n}]"

    def cuadro(self, a, qmp):
        clase = self.cuadros.agregar(a)
        t = time.time() - self.t0
        if self.luks != "no":
            self.clave(clase, t, qmp)
        # LightDM firme en tres cuadros seguidos: ya se vio la transición.
        if self.cuadros.clases()[-3:] == ["lightdm"] * 3 or t > 300:
            self.mirando = False

    def escribir(self, qmp, texto):
        for c in texto:
            qmp.tecla(teclas_latam(c))
            time.sleep(0.12)

    def puntos(self, qmp, esperados):
        """Los puntos que se ven en el campo. Espera un poco: la animación
        corre con la prioridad más baja."""
        limite = time.time() + 5
        while True:
            a = self.p.captura(qmp, f"luks-puntos-{self.fw}" if self.n == 1 else None)
            n = pantalla.contar_puntos(a) if a is not None else -1
            if n == esperados or time.time() > limite:
                return n
            time.sleep(0.2)

    def clave(self, clase, t, qmp):
        p = self.p
        if self.luks == "esperando":
            if clase == "luks":
                time.sleep(1.0)
                if self.n == 1:
                    p.captura(qmp, f"luks-campo-{self.fw}")
                texto = RESPALDO if p.usar_respaldo else CLAVE
                self.escribir(qmp, texto)
                esperados = min(len(texto), MAX_PUNTOS)
                puntos = self.puntos(qmp, esperados)
                if puntos == esperados:
                    p.anotar("PASA", f"{self.etiqueta()} F1-9: el campo de la clave muestra un punto por tecla ({puntos})")
                else:
                    p.anotar("NO PASA", f"{self.etiqueta()} F1-9: se escribieron {len(texto)} teclas y el campo muestra {puntos} puntos")
                qmp.tecla(["ret"])
                self.intentos += 1
                self.t_enter = time.time()
                self.oculto = False
                self.luks = "probando"
            elif t > 120 and self.intentos == 0:
                p.anotar("NO PASA", f"{self.etiqueta()} F1-9: en 2 minutos no apareció el campo de la clave de Plymouth; se escribe a ciegas")
                self.escribir(qmp, RESPALDO if p.usar_respaldo else CLAVE)
                qmp.tecla(["ret"])
                self.intentos += 1
                self.luks = "fin"
        elif self.luks == "probando":
            if clase != "luks":
                self.oculto = True
            pasado = time.time() - self.t_enter
            if clase == "luks" and (self.oculto or pasado > 6):
                # Volvió a pedir la clave: la anterior no entró.
                if not p.usar_respaldo:
                    p.clave_ok = False
                    p.usar_respaldo = True
                    p.anotar("NO PASA", f"{self.etiqueta()} F0-11: la clave con ñ y @ (teclado la-latin1) no abrió el disco; se sigue con la de respaldo, solo letras y números")
                else:
                    p.anotar("NO PASA", f"{self.etiqueta()} F0-11: tampoco entró la clave de respaldo")
                self.luks = "esperando" if self.intentos < 3 else "fin"
            elif clase not in pantalla.ANIMACION or self.inicio is not None:
                self.luks = "fin"
                if not p.usar_respaldo and p.clave_ok is None:
                    p.clave_ok = True
                    p.anotar("PASA", f"{self.etiqueta()} F0-11: la clave con ñ y @ abrió el disco desde Plymouth (teclado la-latin1 en el initramfs)")
                elif p.usar_respaldo and not p.respaldo_anotado:
                    p.respaldo_anotado = True
                    p.anotar("DATO", f"{self.etiqueta()} la clave de respaldo abrió el disco")

    def cerrar(self):
        """Lo que se vio en el arranque (F1-9)."""
        if self.cerrado:
            return
        self.cerrado = True
        c = self.cuadros
        if not c.lista:
            return
        et = f"{self.etiqueta()} F1-9:"
        self.p.anotar("DATO", f"{et} con el kernel {self.kernel}, en segundos: {c.tramos()}")
        cierre = c.cierre("lightdm") if c.animacion() else None
        c.hoja(os.path.join(self.p.salida, f"transicion-{self.fw}-{self.agente or self.n}.jpg"),
               cierre[0] if cierre else len(c.lista))
        if not c.animacion():
            self.p.anotar("NO PASA", f"{et} no se vio la animación en ningún cuadro")
            return
        self.p.anotar("PASA", f"{et} la animación se ve desde los {c.lista[c.animacion()[0]][0]:.1f} s")
        malos, todos = c.a_medias()
        if malos:
            self.p.anotar("NO PASA", f"{et} con el kernel {self.kernel}, el fondo de la animación quedó a medias "
                                     f"en {malos} de {todos} cuadros")
        else:
            self.p.anotar("PASA", f"{et} con el kernel {self.kernel}, el fondo llena la pantalla en los {todos} cuadros")
        if not cierre:
            self.p.anotar("NO PASA", f"{et} LightDM no apareció en las capturas")
            return
        medio = cierre[1]
        detalle = ", ".join(f"{k} {v:.1f} s" for k, v in medio.items()) or "nada"
        if "texto" in medio:
            self.p.anotar("NO PASA", f"{et} entre la animación y LightDM se ve la consola ({detalle})")
        else:
            self.p.anotar("PASA", f"{et} de la animación a LightDM sin que se vea la consola (en el medio: {detalle})")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--disco", required=True)
    ap.add_argument("--esquema", choices=["ext4", "luks"], required=True)
    ap.add_argument("--salida", required=True)
    ap.add_argument("--maquina")
    a = ap.parse_args()
    os.makedirs(a.salida, exist_ok=True)
    p = Prueba(a)
    print("KVM:", "sí" if os.access("/dev/kvm", os.R_OK | os.W_OK) else "no (TCG, mucho más lento)", flush=True)
    for fw in ("uefi", "bios"):
        p.firmware(fw)
    if p.a.esquema == "luks" and p.clave_ok is None:
        p.anotar("NO PASA", "F0-11: no se llegó a probar la clave de LUKS")
    try:
        os.remove(os.path.join(a.salida, "tmp-captura.ppm"))
    except OSError:
        pass
    return 1 if p.fallas else 0


if __name__ == "__main__":
    sys.exit(main())
