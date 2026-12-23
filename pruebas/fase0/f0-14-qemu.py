#!/usr/bin/env python3
"""F0-14, ensayo: arranca la ISO de la GT 740 en QEMU antes de darla.

QEMU no tiene una NVIDIA, así que esto no prueba el controlador: prueba
que cada entrada del menú llega a donde dice y que pulso-diag deja sus
archivos en la memoria PULSO-DIAG. La prueba de verdad es en el equipo.

Uso: f0-14-qemu.py --iso ISO --modo nvidia|vesa|nouveau --salida DIR
Necesita mtools y dosfstools para la memoria de prueba.
"""
import argparse
import importlib.util
import os
import shutil
import subprocess
import sys
import time

AQUI = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("f0_1", os.path.join(AQUI, "f0-1-qemu.py"))
f0_1 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(f0_1)

# Cuántas veces hay que bajar en el menú de isolinux.
POSICION = {"nvidia": 0, "vesa": 1, "nouveau": 2}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--iso", required=True)
    ap.add_argument("--modo", choices=sorted(POSICION), required=True)
    ap.add_argument("--salida", required=True)
    a = ap.parse_args()

    os.makedirs(a.salida, exist_ok=True)
    resultado = open(os.path.join(a.salida, "resultado.txt"), "w", encoding="utf-8")
    fallas = 0

    def comprobar(bien, texto):
        nonlocal fallas
        linea = f"{'PASA' if bien else 'NO PASA'}: [{a.modo}] {texto}"
        print(linea, flush=True)
        resultado.write(linea + "\n")
        resultado.flush()
        if not bien:
            fallas += 1
            print(f"::error title=F0-14 {a.modo}::{texto}", flush=True)
        return bien

    def captura(nombre):
        qmp.captura(os.path.abspath(os.path.join(a.salida, nombre)))

    tmp = os.path.abspath(os.path.join(a.salida, "tmp"))
    os.makedirs(tmp, exist_ok=True)
    memoria = os.path.join(tmp, "memoria.img")
    with open(memoria, "wb") as f:
        f.truncate(64 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-n", "PULSO-DIAG", memoria], check=True)

    serie_sock = os.path.join(tmp, "serie.sock")
    qmp_sock = os.path.join(tmp, "qmp.sock")
    kvm = os.access("/dev/kvm", os.R_OK | os.W_OK)
    cmd = ["qemu-system-x86_64", "-machine", "q35", "-m", "3072", "-smp", "2",
           "-accel", "kvm" if kvm else "tcg", "-cpu", "host" if kvm else "max",
           "-cdrom", a.iso, "-boot", "d", "-vga", "std", "-display", "none",
           "-nic", "user,model=virtio-net-pci",
           "-device", "qemu-xhci",
           "-drive", f"if=none,id=usb,format=raw,file={memoria}",
           "-device", "usb-storage,drive=usb",
           "-chardev", f"socket,id=s0,path={serie_sock},server=on,wait=on",
           "-serial", "chardev:s0",
           "-qmp", f"unix:{qmp_sock},server=on,wait=off", "-no-reboot"]
    print("QEMU:", " ".join(cmd), flush=True)
    qemu = subprocess.Popen(cmd, stdout=open(os.path.join(a.salida, "qemu.txt"), "w"),
                            stderr=subprocess.STDOUT)
    try:
        serie = f0_1.Serie(serie_sock, os.path.join(a.salida, "serie.log"))
        qmp = f0_1.Qmp(qmp_sock)
        time.sleep(8)
        for tecla in ["down"] * POSICION[a.modo]:
            qmp.orden("send-key", keys=[{"type": "qcode", "data": tecla}])
            time.sleep(0.5)
        captura("menu.png")
        qmp.orden("send-key", keys=[{"type": "qcode", "data": "ret"}])

        if not comprobar(serie.esperar(r"login:", 300) is not None, "la live llega a 'login:'"):
            captura("atascado.png")
            return 1
        serie.escribir("root\n")
        serie.esperar(r"[Pp]assword:", 30)
        serie.escribir("voidlinux\n")
        serie.esperar(r"# ", 30)
        serie.comando("dmesg -n 1; stty cols 200", 30)

        cmdline = serie.comando("cat /proc/cmdline") or ""
        comprobar(f"pulso.video={a.modo}" in cmdline and "ibt=off" in cmdline,
                  f"arrancó la entrada elegida ({cmdline.strip()})")
        sesion = serie.comando("for i in $(seq 90); do pgrep -x xfce4-session >/dev/null && break; "
                               "sleep 2; done; pgrep -a xfce4-session; pgrep -a Xorg", 240) or ""
        if not comprobar("xfce4-session" in sesion, "LightDM entra solo a XFCE"):
            print(serie.comando("cat /var/log/Xorg.0.log /var/log/lightdm/lightdm.log", 60), flush=True)
        time.sleep(12)
        captura("escritorio.png")
        modulos = serie.comando("lsmod | awk '{print $1}' | tr '\\n' ' '") or ""
        usa = serie.comando("grep -m 3 -E 'VESA\\(0\\)|modeset\\(0\\)|FBDEV\\(0\\)' /var/log/Xorg.0.log") or ""
        print(f"--- módulos: {modulos}\n--- Xorg: {usa}", flush=True)
        cargados = modulos.split()

        if a.modo == "nvidia":
            comprobar("nouveau" not in cargados, "nouveau no carga")
            carga = serie.comando("modprobe nvidia 2>&1; dmesg | grep -i nvrm | tail -n 4") or ""
            print(f"--- nvidia\n{carga}", flush=True)
            comprobar("NVRM" in carga and "No such device" in carga,
                      "nvidia.ko se inserta en el kernel y solo se queja de que no hay tarjeta")
        elif a.modo == "vesa":
            dispositivos = serie.comando("ls /dev/dri /dev/fb0 2>&1") or ""
            comprobar("card0" not in dispositivos and "VESA(0)" in usa,
                      "sin /dev/dri, como en la GT 740, Xorg dibuja con vesa")
        else:
            comprobar("nouveau" in cargados, "nouveau carga después de guardar el estado")

        if a.modo == "nouveau":
            try:
                qemu.wait(300)
                comprobar(True, "el equipo se apaga solo al terminar")
            except subprocess.TimeoutExpired:
                comprobar(False, "el equipo se apaga solo al terminar")
                captura("sin-apagar.png")
        else:
            time.sleep(75)
            serie.escribir("poweroff\n")
            try:
                qemu.wait(90)
            except subprocess.TimeoutExpired:
                pass
    except (EOFError, RuntimeError, OSError) as e:
        comprobar(False, f"la prueba se cortó: {e}")
    finally:
        if qemu.poll() is None:
            qemu.kill()
            qemu.wait()
        lista = subprocess.run(["mdir", "-/", "-b", "-i", memoria, "::"],
                               capture_output=True, text=True).stdout
        print(f"--- memoria PULSO-DIAG\n{lista}", flush=True)
        pedidos = ["dmesg-", "estado-", "Xorg-", "controlador-"]
        if a.modo == "nouveau":
            pedidos += ["dmesg-antes", "dmesg-carga"]
        faltan = [p for p in pedidos if p not in lista]
        comprobar(f"{a.modo}-" in lista and not faltan,
                  f"pulso-diag guardó sus archivos en la memoria (faltan: {faltan or 'ninguno'})")
        diag = os.path.join(a.salida, "memoria")
        os.makedirs(diag, exist_ok=True)
        subprocess.run(["mcopy", "-s", "-n", "-i", memoria, "::*", diag], check=False)
        shutil.rmtree(tmp, ignore_errors=True)
    return 1 if fallas else 0


if __name__ == "__main__":
    sys.exit(main())
