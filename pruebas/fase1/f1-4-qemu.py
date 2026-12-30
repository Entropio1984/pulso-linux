#!/usr/bin/env python3
"""F1-4, F1-5 y adelantos de F1-8 y F1-9: el sistema con pulso-base y XFCE,
en marcha normal, en modo gráfico seguro y con fallas en el arranque.

Arranca en QEMU el disco que arma sistema/imagen.sh. Lo que se mira está
en sistema/agente.sh, que corre adentro y manda un renglón por resultado
por el segundo puerto serie; de este lado se anota, se sacan las capturas
y se escribe lo que pide, como si alguien estuviera frente al teclado. Y
hasta la pantalla de inicio se mira todo lo que se va viendo: después de
la animación no tiene que aparecer la consola, ni quedar en negro.

Uso: f1-4-qemu.py --sistema DIR --caso CASO --salida DIR
Deja en DIR: serie.log (el arranque), agente.log, las capturas y
resultado.txt. Necesita python3-pil y python3-numpy.
"""
import argparse
import importlib.util
import os
import re
import shutil
import subprocess
import sys
import threading
import time

from PIL import Image
import numpy as np

import pantalla

AQUI = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "f0_1", os.path.join(AQUI, "..", "fase0", "f0-1-qemu.py"))
f0_1 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(f0_1)

CASOS = {
    "normal": {"firmware": "bios", "kernel": "pulso.prueba=normal", "animacion": True},
    # QEMU le pasa el arranque al kernel con la pantalla en modo de texto, y
    # sin controlador no hay dónde dibujar la animación.
    "seguro-bios": {"firmware": "bios", "kernel": "pulso.prueba=seguro pulso.video=seguro"},
    "seguro-uefi": {"firmware": "uefi", "kernel": "pulso.prueba=seguro pulso.video=seguro",
                    "animacion": True},
    # Con fallas. Las de los discos y la de Xorg las prepara sistema/etapa1.sh.
    "sin-controlador": {"firmware": "bios",
                        "kernel": "pulso.prueba=sin-controlador modprobe.blacklist=bochs"},
    "sin-escritorio": {"firmware": "bios", "kernel": "pulso.prueba=sin-escritorio"},
    "clave": {"firmware": "bios", "kernel": "pulso.prueba=clave", "disco": "cifrado.img"},
    "emergencia": {"firmware": "bios", "kernel": "pulso.prueba=emergencia"},
    # Aquí no llega a arrancar nada de adentro: lo que diga dracut se lee en
    # el primer puerto serie.
    "sin-disco": {"firmware": "bios", "kernel": "root=LABEL=perdido rd.retry=5 console=ttyS0,115200",
                  "dice": "El arranque se detuvo: no aparece el disco del sistema."},
}
KERNEL = ("root=LABEL=pulso-raiz ro loglevel=4 quiet splash console=ttyS0,115200 console=tty0 "
          "plymouth.ignore-serial-consoles")
# Los límites, en segundos y con KVM. Sin KVM todo tarda más, y se
# multiplican por LENTO.
SILENCIO = 240     # sin noticias de adentro
DIBUJAR = 30       # la pantalla de inicio, desde que arranca su programa
NEGRO = 1.0        # entre la animación y ella: lo que tarda Xorg en cambiar de modo
LENTO = 6


def limpio(texto):
    """Sin los códigos de pantalla: el firmware UEFI escribe en los dos puertos."""
    return re.sub(r"\x1b\[[0-9;=?]*[A-Za-z]", "", texto)


class Mirar(threading.Thread):
    """Saca una captura tras otra, por su propia conexión con QEMU."""

    def __init__(self, tmp):
        super().__init__(daemon=True)
        self.qmp = f0_1.Qmp(f"{tmp}/mirar.sock")
        self.archivo = f"{tmp}/cuadro.ppm"
        self.cuadros = pantalla.Cuadros()
        self.inicio = threading.Event()
        self.alcanza = threading.Event()

    def run(self):
        while not self.alcanza.wait(pantalla.INTERVALO):
            try:
                if "return" in self.qmp.orden("screendump", filename=self.archivo):
                    with Image.open(self.archivo) as im:
                        clase = self.cuadros.agregar(np.asarray(im.convert("RGB")))
                    if clase == "otro" and self.cuadros.animacion():
                        self.inicio.set()
            except (OSError, ValueError):
                return  # QEMU se cerró

    def terminar(self, espera=0):
        """Deja de mirar. ESPERA: los segundos que le da a la pantalla de
        inicio para dibujarse; el agente solo sabe que su programa corre."""
        self.inicio.wait(espera)
        self.alcanza.set()
        self.join()


def orden_qemu(a, caso, tmp, kvm):
    mecanico = os.path.join(tmp, "mecanico.img")
    with open(mecanico, "wb") as f:
        f.truncate(64 * 1024 * 1024)
    cmd = ["qemu-system-x86_64", "-machine", "q35", "-m", "2048", "-smp", "2",
           "-accel", "kvm" if kvm else "tcg", "-cpu", "host" if kvm else "max",
           "-kernel", os.path.join(a.sistema, "vmlinuz"),
           "-initrd", os.path.join(a.sistema, "initramfs.img"),
           "-append", f"{KERNEL} {caso['kernel']}",
           # Un SSD y un disco mecánico, para ver qué hace cada regla.
           "-drive", f"if=none,id=ssd,format=raw,snapshot=on,discard=unmap,file={a.sistema}/disco.img",
           "-device", "ide-hd,drive=ssd,bus=ide.0,rotation_rate=1",
           "-drive", f"if=none,id=mecanico,format=raw,file={mecanico}",
           "-device", "ide-hd,drive=mecanico,bus=ide.1,rotation_rate=7200",
           "-vga", "std", "-display", "none",
           "-audiodev", "none,id=sonido", "-device", "intel-hda", "-device", "hda-duplex,audiodev=sonido",
           "-nic", "user,model=virtio-net-pci",
           "-serial", f"file:{os.path.join(a.salida, 'serie.log')}",
           "-chardev", f"socket,id=agente,path={tmp}/agente.sock,server=on,wait=on",
           "-serial", "chardev:agente",
           "-qmp", f"unix:{tmp}/qmp.sock,server=on,wait=off",
           "-qmp", f"unix:{tmp}/mirar.sock,server=on,wait=off", "-no-reboot"]
    if "disco" in caso:
        cmd += ["-drive", f"if=none,id=otro,format=raw,snapshot=on,file={a.sistema}/{caso['disco']}",
                "-device", "ide-hd,drive=otro,bus=ide.2"]
    if caso["firmware"] == "uefi":
        codigo = f0_1.primero_que_exista(f0_1.OVMF_CODIGO)
        variables = f0_1.primero_que_exista(f0_1.OVMF_VARIABLES)
        if not codigo or not variables:
            sys.exit("falta OVMF para arrancar en UEFI")
        copia = os.path.join(tmp, "OVMF_VARS.fd")
        shutil.copy(variables, copia)
        cmd += ["-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={codigo}",
                "-drive", f"if=pflash,format=raw,unit=1,file={copia}"]
    return cmd


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sistema", required=True, help="carpeta con disco.img, vmlinuz e initramfs.img")
    ap.add_argument("--caso", choices=CASOS, required=True)
    ap.add_argument("--salida", required=True)
    a = ap.parse_args()
    a.salida = os.path.abspath(a.salida)
    tmp = os.path.join(a.salida, "tmp")
    os.makedirs(tmp, exist_ok=True)
    resultado = open(os.path.join(a.salida, "resultado.txt"), "w", encoding="utf-8")
    fallas = 0

    def anotar(estado, texto):
        nonlocal fallas
        linea = f"{estado}: [{a.caso}] {texto}"
        print(linea, flush=True)
        resultado.write(linea + "\n")
        resultado.flush()
        if estado == "NO PASA":
            fallas += 1
            print(f"::error title=F1-4 {a.caso}::{texto}", flush=True)

    def captura(nombre):
        qmp.captura(os.path.join(a.salida, nombre + ".png"))

    def teclas(juntas):
        qmp.orden("send-key", keys=[{"type": "qcode", "data": t} for t in juntas])

    def escribir(texto):
        for letra in texto:
            teclas([letra])
        teclas(["ret"])

    def arranque():
        with open(os.path.join(a.salida, "serie.log"), encoding="utf-8", errors="replace") as f:
            return limpio(f.read())

    kvm = os.access("/dev/kvm", os.R_OK | os.W_OK)
    cmd = orden_qemu(a, CASOS[a.caso], tmp, kvm)
    print("QEMU:", " ".join(cmd), flush=True)
    print("KVM:", "sí" if kvm else "no (mucho más lento)", flush=True)
    qemu = subprocess.Popen(cmd, stdout=open(os.path.join(a.salida, "qemu.txt"), "w"),
                            stderr=subprocess.STDOUT)
    lento = 1 if kvm else LENTO
    paciencia = SILENCIO * lento

    def con_agente():
        while True:
            renglon = agente.esperar(r"\n", paciencia)
            if renglon is None:
                captura("atascado")
                anotar("NO PASA", f"{paciencia} s sin noticias del sistema")
                return
            renglon = limpio(renglon).strip()
            pedido, _, texto = renglon.partition(" ")
            if pedido == "FIN":
                break
            if pedido in ("PASA", "NO-PASA", "DATO"):
                anotar(pedido.replace("-", " "), texto)
            elif pedido == "CAPTURA":
                if mirar.is_alive():
                    animacion = CASOS[a.caso].get("animacion")
                    mirar.terminar(DIBUJAR * lento if animacion else 0)
                    if animacion:
                        de_la_animacion_al_inicio(mirar.cuadros)
                captura(texto)
            elif pedido == "ESCRIBIR":
                escribir(texto)
            elif pedido == "TECLAS":
                teclas(texto.split("-"))
            elif pedido:
                print(renglon, flush=True)
        try:
            qemu.wait(60)
        except subprocess.TimeoutExpired:
            anotar("NO PASA", "el equipo no se apagó en 60 s")

    def de_la_animacion_al_inicio(c):
        anotar("DATO", f"lo que se vio, en segundos: {c.tramos()}")
        cierre = c.cierre("otro") if c.animacion() else None
        c.hoja(os.path.join(a.salida, "transicion.png"), cierre[0] if cierre else len(c.lista))
        if not cierre:
            anotar("NO PASA", "no se vio la animación, o después de ella la pantalla de inicio")
            return
        malos, todos = c.a_medias()
        if malos:
            anotar("NO PASA", f"el fondo de la animación quedó a medias en {malos} de {todos} cuadros")
        else:
            anotar("PASA", f"la animación se ve, con el fondo entero en los {todos} cuadros")
        negro, texto = (cierre[1].get(k, 0) for k in ("negro", "texto"))
        detalle = ", ".join(f"{k} {v:.1f} s" for k, v in cierre[1].items()) or "nada"
        if texto or negro > NEGRO * lento:
            anotar("NO PASA", f"entre la animación y la pantalla de inicio se ve: {detalle}")
        else:
            anotar("PASA", f"de la animación a la pantalla de inicio sin consola ni negro (en el medio: {detalle})")

    def sin_agente(dice):
        limite = time.time() + paciencia
        while dice not in arranque() and time.time() < limite:
            time.sleep(1)
        if dice in arranque():
            anotar("PASA", f"dracut dice: {dice}")
        else:
            anotar("NO PASA", f"no apareció \"{dice}\"")
        time.sleep(3)
        captura("pantalla")

    try:
        agente = f0_1.Serie(f"{tmp}/agente.sock", os.path.join(a.salida, "agente.log"))
        qmp = f0_1.Qmp(f"{tmp}/qmp.sock")
        mirar = Mirar(tmp)
        mirar.start()
        if "dice" in CASOS[a.caso]:
            sin_agente(CASOS[a.caso]["dice"])
        else:
            con_agente()
    except (EOFError, RuntimeError, OSError) as e:
        anotar("NO PASA", f"la prueba se cortó: {e}")
    finally:
        if qemu.poll() is None:
            qemu.kill()
            qemu.wait()
        shutil.rmtree(tmp, ignore_errors=True)
    if fallas:
        # Lo que dijo el arranque, para entender qué pasó sin bajar nada.
        print("--- fin del arranque\n" + "\n".join(arranque().splitlines()[-60:]), flush=True)
    return 1 if fallas else 0


if __name__ == "__main__":
    sys.exit(main())
