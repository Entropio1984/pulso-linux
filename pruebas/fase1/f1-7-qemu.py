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
import io
import os
import shutil
import subprocess
import sys
import tarfile
import time

import maquina
import pantalla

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
# La "/" en cada teclado.
BARRA = {"es": ("shift", "7"), "en": "slash", "pt": "ro"}
# Los límites, en segundos y con KVM. Sin KVM se multiplican por LENTO.
MENU = 60          # el menú, desde que se enciende el equipo
ESCRITORIO = 120   # el escritorio, desde que se elige
SILENCIO = 180     # sin noticias de adentro
VACIA = 4.0        # la pantalla sin el logo: lo que tarda en abrirse Xorg
LENTO = 6


def orden_qemu(iso, caso, tmp, kvm):
    cmd = ["qemu-system-x86_64", "-machine", "q35", "-m", str(caso["ram"]), "-smp", "2",
           *maquina.procesador(kvm),
           # Con "std", Ventoy en una UEFI dibuja en una pantalla que QEMU no
           # sabe capturar.
           "-vga", "virtio" if caso["ventoy"] else "std", "-display", "none",
           "-audiodev", "none,id=sonido", "-device", "intel-hda", "-device", "hda-duplex,audiodev=sonido",
           "-nic", "user,model=virtio-net-pci",
           "-drive", f"if=virtio,format=raw,readonly=on,file={tmp}/agente.img",
           "-chardev", f"socket,id=serie,path={tmp}/serie.sock,server=on,wait=on", "-serial", "chardev:serie",
           "-qmp", f"unix:{tmp}/qmp.sock,server=on,wait=off",
           "-qmp", f"unix:{tmp}/mirar.sock,server=on,wait=off", "-no-reboot"]
    if caso["firmware"] != "bios":
        cmd += maquina.uefi(tmp, 32 if caso["firmware"] == "uefi32" else 64)
    if caso["medio"] == "dvd":
        cmd += ["-drive", f"if=none,id=dvd,media=cdrom,readonly=on,file={iso}",
                "-device", "ide-cd,drive=dvd,bus=ide.0,bootindex=1"]
    elif caso["medio"] == "usb":
        cmd += ["-drive", f"if=none,id=usb,format=raw,snapshot=on,file={iso}", "-device", "qemu-xhci",
                "-device", "usb-storage,id=memoria,drive=usb,removable=on,bootindex=1"]
    else:
        subprocess.run(["xorriso", "-osirrox", "on", "-indev", iso, "-extract", "/boot/vmlinuz", f"{tmp}/vmlinuz",
                        "-extract", "/boot/initrd", f"{tmp}/initrd"], check=True, stderr=subprocess.DEVNULL)
        cmd += ["-kernel", f"{tmp}/vmlinuz", "-initrd", f"{tmp}/initrd", "-append",
                "root=live:CDLABEL=PULSO_LIVE rd.overlay=1 quiet splash loglevel=3 pulso.idioma=es"]
    return cmd


def disco_del_agente(ruta, caso):
    """Un disco que se puede correr con sh: abre lo que trae después de su
    primer bloque y se lo pasa al agente."""
    aqui = os.path.dirname(os.path.abspath(__file__))
    paquete = io.BytesIO()
    with tarfile.open(fileobj=paquete, mode="w") as t:
        for nombre in ("comun.sh", "en-sesion.py", "iso/agente.sh"):
            t.add(os.path.join(aqui, nombre), os.path.basename(nombre))
    variables = " ".join(f"{k.upper()}={caso[k]}" for k in ("idioma", "video", "copia", "mirar"))
    inicio = (f"export A=/tmp/prueba {variables}\nmkdir -p $A\n"
              "dd if=/dev/vda bs=4096 skip=1 status=none | tar -xf - -C $A\n"
              "exec sh $A/agente.sh\n").encode()
    with open(ruta, "wb") as f:
        f.write(inicio + b"\n" * (4096 - len(inicio)) + paquete.getvalue())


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

    def captura(nombre):
        qmp.captura(os.path.join(a.salida, nombre + ".png"))

    def dice(frase, segundos, nombre):
        """Espera a que la pantalla diga FRASE; queda en la captura NOMBRE.
        Devuelve cuántos segundos tardó, o None."""
        archivo, antes, empezo = os.path.join(a.salida, nombre + ".png"), None, time.time()
        while (va := time.time() - empezo) < segundos * lento:
            captura(nombre)
            with open(archivo, "rb") as f:
                ahora = f.read()
            if ahora != antes and frase in maquina.leer(archivo):
                return va
            antes = ahora
            time.sleep(1)
        return None

    def pasar_ventoy():
        """Elige la ISO, y cómo arrancarla, en los menús de Ventoy."""
        if not comprobar(dice("ventoy.net", MENU, "ventoy") is not None, "aparece el menú de Ventoy"):
            return False
        qmp.teclas("ret")
        if not comprobar(dice("grub2 mode", MENU, "ventoy-modo") is not None, "Ventoy pregunta cómo arrancarla"):
            return False
        qmp.escribir((["down"] if caso["ventoy"] == "grub2" else []) + ["ret"])
        return True

    def elegir(*pasos):
        """Baja en el menú tantas veces como diga cada PASO, y entra."""
        if not comprobar(mirar.esperar(MENU * lento, "menu", seguido=1), "aparece el menú de arranque"):
            resultado.anotar("DATO", f"lo que se vio, en segundos: {mirar.cuadros.tramos()}")
            captura("sin-menu")
            return False
        captura("menu")
        for paso in pasos:
            for _ in range(paso):
                qmp.teclas("down")
                time.sleep(0.3)
            captura("menu-elegido")
            qmp.teclas("ret")
            time.sleep(1)
        return True

    def llega_al_escritorio(elegido):
        # Sin controlador en una BIOS no hay dónde dibujar la animación.
        animacion = caso["video"] == "normal" or caso["firmware"] != "bios"
        llego = mirar.esperar(ESCRITORIO * lento, "otro", pantalla.ANIMACION if animacion else ("texto", "negro"),
                              seguido=3, desde=elegido)
        captura("primera-vista")
        mirar.terminar()
        if animacion:
            resultado.animacion(mirar.cuadros, lento, VACIA)
        else:
            resultado.anotar("DATO", f"lo que se vio, en segundos: {mirar.cuadros.tramos()}")
            aviso = next((c for c in mirar.cuadros.textos if "puede tardar un par de minutos" in maquina.leer(c)), None)
            if comprobar(aviso is not None, "mientras tanto, la consola avisa que está arrancando"):
                aviso.save(os.path.join(a.salida, "aviso.png"))
        return comprobar(llego, "aparece el escritorio")

    def abrir_agente():
        """Entra a la consola 2 como cualquiera. Si algo se escribió antes de
        tiempo, volver a empezar no molesta."""
        for intento in range(1, 4):
            qmp.teclas("ctrl", "alt", "f2")
            time.sleep(2)
            for renglon in ("pulso", "pulso"):
                qmp.escribir([*renglon, "ret"])
                time.sleep(2 * (1 if kvm else 3))
            barra = BARRA[caso["idioma"]]
            qmp.escribir([*"sudo", "spc", *"sh", "spc", barra, *"dev", barra, *"vda", "ret"])
            if serie.esperar("INICIO", 15 * lento):
                return comprobar(True, f"se entra a la consola con la cuenta de la live (intento {intento})")
            captura(f"consola-{intento}")
        return comprobar(False, "se entra a la consola con la cuenta de la live")

    def sistema():
        idiomas = {"es": [], "en": [3], "pt": [4]}[caso["idioma"]]
        entrada = 1 if caso["video"] == "seguro" else 2 if caso["copia"] else 0
        if (caso["ventoy"] and not pasar_ventoy()) or not elegir(*idiomas, entrada):
            return
        llega_al_escritorio(len(mirar.cuadros.lista))
        if abrir_agente():
            sacar = {"SACAR": lambda _: qmp.orden("device_del", id="memoria")}
            if maquina.escuchar(serie, qmp, resultado, SILENCIO * lento, sacar):
                maquina.apagarse(qemu, resultado)

    def otras_opciones():
        """La revisión de la memoria USB y la prueba de la RAM."""
        if elegir(5, 0):
            va = dice("bien grabada", 300, "comprobar")
            comprobar(va is not None, f"la memoria USB se revisa, y está bien grabada (en {va or 0:.0f} s)")
            qmp.teclas("ret")
            if elegir(1):
                comprobar(dice("Memtest86", 30, "memtest") is not None, "abre la prueba de la memoria RAM")

    def sin_la_memoria():
        """Con el kernel y el initramfs de la ISO, pero sin la ISO."""
        va = dice("El arranque se detuvo: no se puede leer la memoria USB", 100, "falta")
        comprobar(va is not None, f"sin la memoria USB explica qué hacer (a los {va or 0:.0f} s)")
        qmp.teclas("ctrl", "alt", "delete")
        try:
            qemu.wait(20 * lento)
            comprobar(True, "Ctrl+Alt+Supr reinicia el equipo")
        except subprocess.TimeoutExpired:
            comprobar(False, "Ctrl+Alt+Supr reinicia el equipo")

    disco_del_agente(f"{tmp}/agente.img", caso)
    kvm = maquina.hay_kvm()
    lento = 1 if kvm else LENTO
    cmd = orden_qemu(os.path.abspath(a.iso), caso, tmp, kvm)
    print("QEMU:", " ".join(cmd), flush=True)
    print("KVM:", "sí" if kvm else "no (mucho más lento)", flush=True)
    qemu = subprocess.Popen(cmd, stdout=open(os.path.join(a.salida, "qemu.txt"), "w"), stderr=subprocess.STDOUT)
    try:
        serie = maquina.Serie(f"{tmp}/serie.sock", os.path.join(a.salida, "agente.log"))
        qmp = maquina.Qmp(f"{tmp}/qmp.sock")
        mirar = maquina.Mirar(f"{tmp}/mirar.sock", f"{tmp}/cuadro.ppm")
        mirar.start()
        if caso["medio"] == "ninguno":
            sin_la_memoria()
        elif "otras" in caso:
            otras_opciones()
        else:
            sistema()
    except (EOFError, RuntimeError, OSError) as e:
        resultado.anotar("NO PASA", f"la prueba se cortó: {e}")
    finally:
        if qemu.poll() is None:
            qemu.kill()
            qemu.wait()
        shutil.rmtree(tmp, ignore_errors=True)
    return 1 if resultado.fallas else 0


if __name__ == "__main__":
    sys.exit(main())
