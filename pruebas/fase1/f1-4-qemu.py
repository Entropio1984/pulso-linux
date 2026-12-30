#!/usr/bin/env python3
"""F1-4, F1-5 y un adelanto de F1-8: el sistema con pulso-base y XFCE.

Arranca en QEMU el disco que arma sistema/imagen.sh. Lo que se mira está
en sistema/agente.sh, que corre adentro y manda un renglón por resultado
por el segundo puerto serie; de este lado se anota, se sacan las capturas
y se escribe lo que pide, como si alguien estuviera frente al teclado.

Uso: f1-4-qemu.py --sistema DIR --caso CASO --salida DIR
Deja en DIR: serie.log (el arranque), agente.log, las capturas y
resultado.txt.
"""
import argparse
import importlib.util
import os
import re
import shutil
import subprocess
import sys

AQUI = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "f0_1", os.path.join(AQUI, "..", "fase0", "f0-1-qemu.py"))
f0_1 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(f0_1)

CASOS = {
    "normal": {"firmware": "bios", "kernel": "pulso.prueba=normal"},
    "seguro-bios": {"firmware": "bios", "kernel": "pulso.prueba=seguro pulso.video=seguro"},
    "seguro-uefi": {"firmware": "uefi", "kernel": "pulso.prueba=seguro pulso.video=seguro"},
}
KERNEL = ("root=LABEL=pulso-raiz ro loglevel=4 quiet splash console=ttyS0,115200 console=tty0 "
          "plymouth.ignore-serial-consoles")
# Lo más que puede pasar sin noticias de adentro.
SILENCIO = 240


def limpio(texto):
    """Sin los códigos de pantalla: el firmware UEFI escribe en los dos puertos."""
    return re.sub(r"\x1b\[[0-9;=?]*[A-Za-z]", "", texto)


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
           "-qmp", f"unix:{tmp}/qmp.sock,server=on,wait=off", "-no-reboot"]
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

    kvm = os.access("/dev/kvm", os.R_OK | os.W_OK)
    cmd = orden_qemu(a, CASOS[a.caso], tmp, kvm)
    print("QEMU:", " ".join(cmd), flush=True)
    print("KVM:", "sí" if kvm else "no (mucho más lento)", flush=True)
    qemu = subprocess.Popen(cmd, stdout=open(os.path.join(a.salida, "qemu.txt"), "w"),
                            stderr=subprocess.STDOUT)
    try:
        agente = f0_1.Serie(f"{tmp}/agente.sock", os.path.join(a.salida, "agente.log"))
        qmp = f0_1.Qmp(f"{tmp}/qmp.sock")
        while True:
            renglon = agente.esperar(r"\n", SILENCIO if kvm else SILENCIO * 6)
            if renglon is None:
                captura("atascado")
                anotar("NO PASA", f"{SILENCIO} s sin noticias del sistema")
                break
            renglon = limpio(renglon).strip()
            pedido, _, texto = renglon.partition(" ")
            if pedido == "FIN":
                break
            if pedido in ("PASA", "NO-PASA", "DATO"):
                anotar(pedido.replace("-", " "), texto)
            elif pedido == "CAPTURA":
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
    except (EOFError, RuntimeError, OSError) as e:
        anotar("NO PASA", f"la prueba se cortó: {e}")
    finally:
        if qemu.poll() is None:
            qemu.kill()
            qemu.wait()
        shutil.rmtree(tmp, ignore_errors=True)
    if fallas:
        # Lo que dijo el arranque, para entender qué pasó sin bajar nada.
        with open(os.path.join(a.salida, "serie.log"), encoding="utf-8", errors="replace") as f:
            print("--- fin del arranque\n" + limpio("".join(f.readlines()[-60:])), flush=True)
    return 1 if fallas else 0


if __name__ == "__main__":
    sys.exit(main())
