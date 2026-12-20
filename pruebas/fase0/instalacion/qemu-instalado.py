#!/usr/bin/env python3
"""Arranques del disco instalado en QEMU (fase 0, segunda parte).

Arranca el disco que dejó instalar.sh, primero con UEFI y después con
BIOS. En cada firmware, el agente del sistema instalado
(destino/agente.sh) lleva tres arranques: kernel principal, kernel de
respaldo una sola vez (grub-reboot) y vuelta al principal. Escribe en la
consola serie lo que ve (líneas "PULSO-PRUEBA ...") y este programa lo
junta en resultado.txt.

Además, desde afuera:
- Con LUKS, espera el campo de la clave que dibuja el tema de Plymouth,
  escribe la clave por el teclado (QMP send-key, con las posiciones del
  teclado latinoamericano: la clave lleva ñ y @), cuenta los puntos y da
  Enter (F0-11, F0-16).
- Saca capturas seguidas desde que arranca hasta que aparece LightDM y
  clasifica cada una (Plymouth, LightDM, consola de texto, negro), para
  ver si entre Plymouth y LightDM se asoma la consola (F0-16).

Uso: qemu-instalado.py --disco DISCO --esquema ext4|luks --salida DIR
                       [--maquina salida/instalacion/maquina.txt]
Necesita python3-pil y python3-numpy (en el runner, con apt).
"""
import argparse
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import time

import numpy as np
from PIL import Image, ImageDraw

OVMF_CODIGO = ["/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_CODE.fd"]
OVMF_VARIABLES = ["/usr/share/OVMF/OVMF_VARS_4M.fd", "/usr/share/OVMF/OVMF_VARS.fd"]

# Las mismas que instalar.sh.
CLAVE = "pulso-ñ@2026"
RESPALDO = "pulso2026"

INTERVALO = 0.35          # segundos entre capturas mientras se mira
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
        self.log = open(registro, "a", encoding="utf-8", errors="replace")

    def lineas(self):
        try:
            datos = self.s.recv(65536)
        except socket.timeout:
            return []
        if not datos:
            raise EOFError("QEMU cerró la consola serie")
        texto = datos.decode("utf-8", errors="replace")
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


def clasificar(a):
    """plymouth, luks (Plymouth con el campo de la clave), lightdm, texto, negro u otro."""
    s = a[::4, ::4].astype(np.int16)
    r, g, b = s[..., 0], s[..., 1], s[..., 2]
    if ((abs(r - 37) <= 30) & (abs(g - 99) <= 35) & (abs(b - 235) <= 35)).mean() > 0.30:
        return "lightdm"
    if ((abs(r - 7) <= 10) & (abs(g - 11) <= 10) & (abs(b - 26) <= 12)).mean() > 0.80:
        return "luks" if campo_visible(a) else "plymouth"
    if ((r < 12) & (g < 12) & (b < 12)).mean() > 0.80:
        return "texto" if ((r > 140) & (g > 140) & (b > 140)).mean() > 0.002 else "negro"
    return "otro"


def banda(a):
    h = a.shape[0]
    return a[int(h * 0.62):int(h * 0.85)].astype(np.int16)


def campo_visible(a):
    z = banda(a)
    cian = (z[..., 1] > 150) & (z[..., 2] > 200) & (z[..., 0] < 100)
    return int(cian.sum()) > 150


def contar_puntos(a):
    """Puntos blancos en la fila del centro del campo."""
    z = banda(a)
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
                    m = re.search(r"cierre de Plymouth en este arranque: (\w+)", texto)
                    if m:
                        b.cierre = m.group(1)
                elif orden.startswith("CAPTURA"):
                    nombre = orden.split()[1] if len(orden.split()) > 1 else f"inicio-{fw}"
                    self.captura(qmp, nombre)
                    b.mirando = False
                elif orden.startswith("REINICIO"):
                    print(f"--- [{fw}] el agente reinicia", flush=True)
                    reinicio = time.time()
                elif orden.startswith("APAGADO"):
                    self.apagado = True
            if b.mirando and time.time() - b.ultima >= INTERVALO:
                b.ultima = time.time()
                a = self.captura(qmp, None)
                if a is not None:
                    b.cuadro(a, qmp)
            elif not b.mirando:
                qmp.orden("query-status")  # para recibir los eventos
                time.sleep(0.2)
            if "RESET" in qmp.eventos:
                qmp.eventos.clear()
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
        self.cuadros = []          # (segundos, clase, miniatura)
        self.agente = None
        self.inicio = None
        self.cierre = "?"
        self.luks = "esperando" if prueba.a.esquema == "luks" else "no"
        self.intentos = 0
        self.t_enter = 0.0
        self.oculto = False
        self.cerrado = False

    def etiqueta(self):
        return f"[{self.fw} {self.agente or self.n}]"

    def cuadro(self, a, qmp):
        t = time.time() - self.t0
        clase = clasificar(a)
        mini = Image.fromarray(a).resize((256, 192))
        self.cuadros.append((t, clase, mini))
        if self.luks != "no":
            self.clave(a, clase, t, qmp)
        # LightDM firme en tres cuadros seguidos: ya se vio la transición.
        if len(self.cuadros) >= 3 and all(c[1] == "lightdm" for c in self.cuadros[-3:]):
            self.mirando = False
        if t > 300:
            self.mirando = False

    def escribir(self, qmp, texto):
        for c in texto:
            qmp.tecla(teclas_latam(c))
            time.sleep(0.12)

    def clave(self, a, clase, t, qmp):
        p = self.p
        primera = self.n == 1
        if self.luks == "esperando":
            if clase == "luks":
                time.sleep(1.0)
                if primera:
                    p.captura(qmp, f"luks-campo-{self.fw}")
                texto = RESPALDO if p.usar_respaldo else CLAVE
                self.escribir(qmp, texto)
                time.sleep(0.8)
                b = p.captura(qmp, f"luks-puntos-{self.fw}" if primera else None)
                puntos = contar_puntos(b) if b is not None else -1
                esperados = min(len(texto), MAX_PUNTOS)
                if puntos == esperados:
                    p.anotar("PASA", f"{self.etiqueta()} F0-16: el campo de la clave muestra un punto por tecla ({puntos})")
                else:
                    p.anotar("NO PASA", f"{self.etiqueta()} F0-16: se escribieron {len(texto)} teclas y el campo muestra {puntos} puntos")
                qmp.tecla(["ret"])
                self.intentos += 1
                self.t_enter = time.time()
                self.oculto = False
                self.luks = "probando"
            elif t > 120 and self.intentos == 0:
                p.anotar("NO PASA", f"{self.etiqueta()} F0-16: en 2 minutos no apareció el campo de la clave de Plymouth; se escribe a ciegas")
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
            elif clase in ("lightdm", "texto", "otro") or self.inicio is not None:
                self.luks = "fin"
                if not p.usar_respaldo and p.clave_ok is None:
                    p.clave_ok = True
                    p.anotar("PASA", f"{self.etiqueta()} F0-11: la clave con ñ y @ abrió el disco desde Plymouth (teclado la-latin1 en el initramfs)")
                elif p.usar_respaldo and not p.respaldo_anotado:
                    p.respaldo_anotado = True
                    p.anotar("DATO", f"{self.etiqueta()} la clave de respaldo abrió el disco")

    def cerrar(self):
        if self.cerrado:
            return
        self.cerrado = True
        c = self.cuadros
        if not c:
            return
        clases = [x[1] for x in c]
        et = self.etiqueta()
        resumen = " ".join(f"{t:.1f}:{k}" for t, k, _ in c if k != "lightdm")[:900]
        self.p.anotar("DATO", f"{et} cuadros (segundos:clase) hasta LightDM: {resumen}")
        if "plymouth" not in clases and "luks" not in clases:
            self.p.anotar("NO PASA", f"{et} F0-16: no se vio la pantalla de Plymouth en ningún cuadro")
            self.hoja(0, len(c))
            return
        primero_p = next(i for i, k in enumerate(clases) if k in ("plymouth", "luks"))
        self.p.anotar("DATO", f"{et} Plymouth en pantalla a los {c[primero_p][0]:.1f} s")
        if "lightdm" not in clases:
            self.p.anotar("NO PASA", f"{et} F0-16: LightDM no apareció en las capturas")
            self.hoja(max(0, len(c) - 12), len(c))
            return
        il = clases.index("lightdm")
        ip = max(i for i in range(il) if clases[i] in ("plymouth", "luks")) if any(
            k in ("plymouth", "luks") for k in clases[:il]) else primero_p
        medio = clases[ip + 1:il]
        dur = lambda k: sum(1 for x in medio if x == k) * INTERVALO
        texto = sum(1 for x in medio if x == "texto")
        detalle = (f"cierre {self.cierre}: Plymouth hasta {c[ip][0]:.1f} s, LightDM a los {c[il][0]:.1f} s; "
                   f"en el medio ~{dur('negro'):.1f} s de negro, ~{dur('texto'):.1f} s de consola de texto"
                   f" y ~{dur('otro'):.1f} s de otra cosa")
        if texto == 0:
            self.p.anotar("PASA", f"{et} F0-16: de Plymouth a LightDM sin que se vea la consola ({detalle})")
        else:
            self.p.anotar("NO PASA", f"{et} F0-16: entre Plymouth y LightDM se ve la consola de texto ({detalle})")
        # Hoja: el primer cuadro de Plymouth y la transición.
        self.hoja(max(0, ip - 3), min(len(c), il + 2), extra=[primero_p])

    def hoja(self, desde, hasta, extra=()):
        indices = sorted(set(list(extra) + list(range(desde, hasta))))[-16:]
        if not indices:
            return
        cols = 4
        filas = (len(indices) + cols - 1) // cols
        hoja = Image.new("RGB", (cols * 260, filas * 214), (40, 40, 40))
        d = ImageDraw.Draw(hoja)
        for j, i in enumerate(indices):
            t, k, mini = self.cuadros[i]
            x, y = (j % cols) * 260 + 2, (j // cols) * 214 + 2
            hoja.paste(mini, (x, y))
            d.text((x + 2, y + 194), f"{t:5.1f} s  {k}", fill=(255, 255, 255))
        hoja.save(os.path.join(self.p.salida, f"transicion-{self.fw}-{self.agente or self.n}.jpg"), quality=75)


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
