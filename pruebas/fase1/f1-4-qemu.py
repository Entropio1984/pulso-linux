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
import os
import shutil
import subprocess
import sys
import time

import maquina
import pantalla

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
    "grafica-lenta": {"firmware": "bios", "kernel": "pulso.prueba=grafica-lenta modprobe.blacklist=bochs"},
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
VACIA = 4.0        # la pantalla sin el logo: lo que tarda en abrirse Xorg
LENTO = 6


def orden_qemu(a, caso, tmp, kvm):
    mecanico = os.path.join(tmp, "mecanico.img")
    with open(mecanico, "wb") as f:
        f.truncate(64 * 1024 * 1024)
    cmd = ["qemu-system-x86_64", "-machine", "q35", "-m", "2048", "-smp", "2",
           *maquina.procesador(kvm),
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
        cmd += maquina.uefi(tmp)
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
    resultado = maquina.Resultado("F1-4", a.caso, a.salida)
    anotar = resultado.anotar

    def captura(nombre):
        qmp.captura(os.path.join(a.salida, nombre + ".png"))

    def arranque():
        with open(os.path.join(a.salida, "serie.log"), encoding="utf-8", errors="replace") as f:
            return maquina.limpio(f.read())

    kvm = maquina.hay_kvm()
    cmd = orden_qemu(a, CASOS[a.caso], tmp, kvm)
    print("QEMU:", " ".join(cmd), flush=True)
    print("KVM:", "sí" if kvm else "no (mucho más lento)", flush=True)
    qemu = subprocess.Popen(cmd, stdout=open(os.path.join(a.salida, "qemu.txt"), "w"),
                            stderr=subprocess.STDOUT)
    lento = 1 if kvm else LENTO
    paciencia = SILENCIO * lento

    def con_agente():
        if maquina.escuchar(agente, qmp, resultado, paciencia, {"CAPTURA": al_capturar}):
            maquina.apagarse(qemu, resultado)

    def al_capturar(nombre):
        """La primera captura es con la pantalla de inicio ya a la vista."""
        if mirar.is_alive():
            if CASOS[a.caso].get("animacion"):
                mirar.esperar(DIBUJAR * lento, "otro", pantalla.ANIMACION)
                mirar.terminar()
                resultado.animacion(mirar.cuadros, lento, VACIA)
            mirar.terminar()
        captura(nombre)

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
        agente = maquina.Serie(f"{tmp}/agente.sock", os.path.join(a.salida, "agente.log"))
        qmp = maquina.Qmp(f"{tmp}/qmp.sock")
        mirar = maquina.Mirar(f"{tmp}/mirar.sock", f"{tmp}/cuadro.ppm")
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
    if resultado.fallas:
        # Lo que dijo el arranque, para entender qué pasó sin bajar nada.
        print("--- fin del arranque\n" + "\n".join(arranque().splitlines()[-60:]), flush=True)
    return 1 if resultado.fallas else 0


if __name__ == "__main__":
    sys.exit(main())
