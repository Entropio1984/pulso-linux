#!/usr/bin/env python3
"""F1-7 y F1-8: la ISO Ligera arranca en los equipos que promete.

Arranca en QEMU la misma ISO que se publica, sin agregarle nada: elige en su
menú con el teclado, mira la animación, espera el escritorio, entra a la
consola 2 con la cuenta de la live y corre iso/agente.sh, que va en otro
disco. Lo que ese agente encuentra llega por el puerto serie.

Uso: f1-7-qemu.py --iso ARCHIVO --caso CASO --salida DIR [--ventoy]
     Con --ventoy, ARCHIVO es la memoria USB que hace iso/ventoy.sh.
Deja en DIR: agente.log, las capturas y resultado.txt. Necesita
python3-pil, python3-numpy, tesseract-ocr y xorriso.
"""
import argparse
import os
import shutil
import subprocess
import sys
import time

import maquina

# Los casos completos son dos; los demás miran lo que cambia en cada uno.
COMUN = {"firmware": "bios", "medio": "usb", "ram": 2048, "idioma": "es", "video": "normal",
         "copia": "", "ventoy": "", "mirar": ""}
CASOS = {
    "bios": {"mirar": "todo"},
    "uefi": {"firmware": "uefi", "mirar": "todo"},
    "uefi32": {"firmware": "uefi32"},
    "bios-dvd": {"medio": "dvd"},
    "uefi-dvd": {"firmware": "uefi", "medio": "dvd"},
    "ingles": {"idioma": "en"},
    "portugues": {"firmware": "uefi", "idioma": "pt"},
    "seguro-bios": {"video": "seguro"},
    "seguro-uefi": {"firmware": "uefi", "video": "seguro"},
    # La RAM, sobre lo que pesa la ISO: para copiarla tiene que sobrar 1 GiB.
    "copia": {"sobra": 1600, "copia": "si"},
    "copia-sin-lugar": {"firmware": "uefi", "sobra": 700, "copia": "no"},
    # Estos no llegan al sistema.
    "otras-bios": {"otras": True},
    "otras-uefi": {"firmware": "uefi", "otras": True},
    "sin-usb": {"medio": "ninguno"},
}
# Con --ventoy, la ISO va adentro de una memoria USB hecha por Ventoy.
VENTOY = {
    "normal-bios": {"ventoy": "normal"},
    "normal-uefi": {"firmware": "uefi", "ventoy": "normal"},
    "grub2-bios": {"ventoy": "grub2"},
    "grub2-uefi": {"firmware": "uefi", "ventoy": "grub2"},
}
# Los límites, en segundos y con KVM.
ESCRITORIO = 120   # el escritorio, desde que se elige
SILENCIO = 180     # sin noticias de adentro


def opciones_qemu(iso, caso, tmp):
    op = ["-m", str(caso["ram"]),
          # Con "std", Ventoy en una UEFI dibuja en una pantalla que QEMU no
          # sabe capturar.
          "-vga", "virtio" if caso["ventoy"] else "std",
          "-audiodev", "none,id=sonido", "-device", "intel-hda", "-device", "hda-duplex,audiodev=sonido",
          "-nic", "user,model=virtio-net-pci",
          "-drive", f"if=virtio,format=raw,readonly=on,file={tmp}/agente.img"]
    if caso["firmware"] != "bios":
        op += maquina.uefi(tmp, 32 if caso["firmware"] == "uefi32" else 64)
    if caso["medio"] == "dvd":
        op += ["-drive", f"if=none,id=dvd,media=cdrom,readonly=on,file={iso}",
               "-device", "ide-cd,drive=dvd,bus=ide.0,bootindex=1"]
    elif caso["medio"] == "usb":
        op += ["-device", "qemu-xhci", *maquina.memoria_usb(iso)]
    else:
        subprocess.run(["xorriso", "-osirrox", "on", "-indev", iso, "-extract", "/boot/vmlinuz", f"{tmp}/vmlinuz",
                        "-extract", "/boot/initrd", f"{tmp}/initrd"], check=True, stderr=subprocess.DEVNULL)
        op += ["-kernel", f"{tmp}/vmlinuz", "-initrd", f"{tmp}/initrd", "-append",
               "root=live:CDLABEL=PULSO_LIVE rd.overlay=1 quiet splash loglevel=3 pulso.idioma=es"]
    return op


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--iso", required=True)
    ap.add_argument("--caso", choices={**CASOS, **VENTOY}, required=True)
    ap.add_argument("--salida", required=True)
    ap.add_argument("--ventoy", action="store_true")
    a = ap.parse_args()
    caso = {**COMUN, **(VENTOY if a.ventoy else CASOS)[a.caso]}
    if "sobra" in caso:
        caso["ram"] = os.path.getsize(a.iso) // 1048576 + caso["sobra"]
    a.salida = os.path.abspath(a.salida)
    tmp = os.path.join(a.salida, "tmp")
    os.makedirs(tmp, exist_ok=True)
    resultado = maquina.Resultado("F1-7", a.caso, a.salida)
    comprobar = resultado.comprobar

    def dice(frase, segundos, nombre):
        """Espera a que la pantalla diga FRASE; queda en la captura NOMBRE.
        Devuelve cuántos segundos tardó, o None."""
        archivo, antes, empezo = equipo.ruta(nombre + ".png"), None, time.time()
        while (va := time.time() - empezo) < segundos * equipo.lento:
            equipo.captura(nombre)
            with open(archivo, "rb") as f:
                ahora = f.read()
            if ahora != antes and frase in maquina.leer(archivo):
                return va
            antes = ahora
            time.sleep(1)
        return None

    def pasar_ventoy():
        """Elige la ISO, y cómo arrancarla, en los menús de Ventoy."""
        if not comprobar(dice("ventoy.net", maquina.MENU, "ventoy") is not None, "aparece el menú de Ventoy"):
            return False
        equipo.qmp.teclas("ret")
        if not comprobar(dice("grub2 mode", maquina.MENU, "ventoy-modo") is not None,
                         "Ventoy pregunta cómo arrancarla"):
            return False
        equipo.qmp.escribir((["down"] if caso["ventoy"] == "grub2" else []) + ["ret"])
        return True

    def sistema():
        idiomas = {"es": [], "en": [3], "pt": [4]}[caso["idioma"]]
        entrada = 1 if caso["video"] == "seguro" else 2 if caso["copia"] else 0
        if (caso["ventoy"] and not pasar_ventoy()) or not equipo.menu(*idiomas, entrada):
            return
        equipo.arranca("el escritorio", ESCRITORIO, caso["video"] == "normal" or caso["firmware"] != "bios")
        if equipo.abrir_agente(caso["idioma"], "vda", "pulso", "pulso"):
            equipo.escuchar(SILENCIO, {"SACAR": lambda _: equipo.qmp.orden("device_del", id="memoria")})

    def otras_opciones():
        """La revisión de la memoria USB y la prueba de la RAM."""
        if equipo.menu(5, 0):
            va = dice("bien grabada", 300, "comprobar")
            comprobar(va is not None, f"la memoria USB se revisa, y está bien grabada (en {va or 0:.0f} s)")
            equipo.qmp.teclas("ret")
            if equipo.menu(1):
                comprobar(dice("Memtest86", 30, "memtest") is not None, "abre la prueba de la memoria RAM")

    def sin_la_memoria():
        """Con el kernel y el initramfs de la ISO, pero sin la ISO."""
        va = dice("El arranque se detuvo: no se puede leer la memoria USB", 100, "falta")
        comprobar(va is not None, f"sin la memoria USB explica qué hacer (a los {va or 0:.0f} s)")
        equipo.qmp.teclas("ctrl", "alt", "delete")
        try:
            equipo.qemu.wait(20 * equipo.lento)
            comprobar(True, "Ctrl+Alt+Supr reinicia el equipo")
        except subprocess.TimeoutExpired:
            comprobar(False, "Ctrl+Alt+Supr reinicia el equipo")

    maquina.disco_del_agente(f"{tmp}/agente.img", "/dev/vda", ["comun.sh", "en-sesion.py", "iso/agente.sh"],
                             **{k.upper(): caso[k] for k in ("idioma", "video", "copia", "mirar")})
    kvm = maquina.hay_kvm()
    print("KVM:", "sí" if kvm else "no (mucho más lento)", flush=True)
    try:
        with maquina.Equipo(opciones_qemu(os.path.abspath(a.iso), caso, tmp), tmp, resultado, kvm) as equipo:
            if caso["medio"] == "ninguno":
                sin_la_memoria()
            elif "otras" in caso:
                otras_opciones()
            else:
                sistema()
    except (EOFError, RuntimeError, OSError) as e:
        resultado.anotar("NO PASA", f"la prueba se cortó: {e}")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return 1 if resultado.fallas else 0


if __name__ == "__main__":
    sys.exit(main())
