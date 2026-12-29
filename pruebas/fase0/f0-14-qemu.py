#!/usr/bin/env python3
"""F0-14, ensayo: arranca la ISO de la GT 740 en QEMU antes de darla.

QEMU no tiene una NVIDIA, así que esto no prueba el controlador: prueba
los menús (isolinux, GRUB en UEFI y GRUB como lo carga Ventoy en modo
grub2), que pulso-video vuelva al video básico cuando debe, que el motivo
quede en la pantalla y que pulso-diag deje sus archivos en la memoria
PULSO-DIAG. La prueba de verdad es en el equipo.

Uso: f0-14-qemu.py --iso ISO --caso CASO --salida DIR
Necesita mtools y dosfstools para la memoria de prueba; los casos
"ventoy", grub-mkrescue con los módulos de i386-pc; el de UEFI, OVMF.
"""
import argparse
import importlib.util
import os
import re
import shutil
import subprocess
import sys
import time

AQUI = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("f0_1", os.path.join(AQUI, "f0-1-qemu.py"))
f0_1 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(f0_1)

# En BIOS, la tarjeta de QEMU va sin EDID: la GT 740 no lo entrega por
# HDMI y es lo que dejaba GRUB en 640x480.
SIN_EDID = ["-vga", "none", "-device", "VGA,edid=off"]

# Cuántas veces hay que bajar en el menú, que es el mismo en todos lados.
POSICION = {"nvidia": 0, "vuelta": 1, "basico": 2, "consola": 3}

# carga:   quién arranca el kernel.
# modo:    la entrada del menú.
# espera:  segundos para confirmar la imagen (pulso-video los lee de
#          -fw_cfg); None: como en un equipo real, solo pide confirmar si
#          dibuja NVIDIA.
# informe: el archivo que deja pulso-informe y lo que tiene que decir.
CASOS = {
    "confirmar": {
        "carga": "isolinux", "modo": "nvidia", "espera": 600,
        "informe": "nvidia", "dice": [r"NVIDIA NO DIBUJA LA PANTALLA \(dibuja modeset\)", "BIOS"],
    },
    "sin-confirmar": {
        "carga": "uefi", "modo": "nvidia", "espera": 15,
        "informe": "nvidia-volvio",
        "dice": ["VOLVIÓ AL VIDEO BÁSICO", "UEFI", "Nadie confirmó la imagen a tiempo"],
    },
    "ventoy-sin-nvidia": {
        "carga": "ventoy", "modo": "nvidia", "espera": None,
        "informe": "nvidia",
        "dice": [r"NVIDIA NO DIBUJA LA PANTALLA \(dibuja modeset\)", "BIOS",
                 "El escritorio abrió, pero no lo dibuja NVIDIA"],
    },
    "vuelta": {
        "carga": "isolinux", "modo": "vuelta", "espera": None,
        "informe": "vuelta-volvio",
        "dice": [r"VOLVIÓ AL VIDEO BÁSICO \(dibuja VESA\)", "BIOS, sin framebuffer",
                 "Pantalla +1280x1024 ", "LightDM cayó tres veces", "pulso-no-existe"],
    },
    "ventoy-vuelta": {
        "carga": "ventoy", "modo": "vuelta", "espera": None,
        "informe": "vuelta-volvio",
        "dice": [r"VOLVIÓ AL VIDEO BÁSICO \(dibuja FBDEV\)", "BIOS, framebuffer de 1280x1024",
                 "Pantalla +1280x1024 ", "LightDM cayó tres veces", "pulso-no-existe"],
    },
    "basico": {
        "carga": "isolinux", "modo": "basico", "espera": None,
        "informe": "basico",
        "dice": [r"VIDEO BÁSICO \(dibuja VESA\)", "BIOS, sin framebuffer",
                 "Pantalla +1280x1024 ", "sin cargar"],
    },
}

# Lo que hace Ventoy en modo grub2 y BIOS: su GRUB busca el grub.cfg del
# ISO, que para la BIOS es un disco, y lo carga.
CARGADOR = """\
insmod iso9660
insmod all_video
search --file --no-floppy --set=root /boot/grub/grub_void.cfg
configfile ($root)/boot/grub/grub.cfg
"""


def cargador_ventoy(tmp):
    arbol = os.path.join(tmp, "cargador")
    os.makedirs(os.path.join(arbol, "boot", "grub"), exist_ok=True)
    with open(os.path.join(arbol, "boot", "grub", "grub.cfg"), "w", encoding="utf-8") as f:
        f.write(CARGADOR)
    salida = os.path.join(tmp, "cargador.iso")
    subprocess.run(["grub-mkrescue", "--directory=/usr/lib/grub/i386-pc", "-o", salida, arbol,
                    "--", "-volid", "CARGADOR"], check=True, capture_output=True)
    return salida


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--iso", required=True)
    ap.add_argument("--caso", choices=sorted(CASOS), required=True)
    ap.add_argument("--salida", required=True)
    a = ap.parse_args()
    caso = CASOS[a.caso]
    modo = caso["modo"]

    os.makedirs(a.salida, exist_ok=True)
    resultado = open(os.path.join(a.salida, "resultado.txt"), "w", encoding="utf-8")
    fallas = 0

    def comprobar(bien, texto):
        nonlocal fallas
        linea = f"{'PASA' if bien else 'NO PASA'}: [{a.caso}] {texto}"
        print(linea, flush=True)
        resultado.write(linea + "\n")
        resultado.flush()
        if not bien:
            fallas += 1
            print(f"::error title=F0-14 {a.caso}::{texto}", flush=True)
        return bien

    def captura(nombre):
        qmp.captura(os.path.abspath(os.path.join(a.salida, nombre)))

    def tecla(nombre):
        qmp.orden("send-key", keys=[{"type": "qcode", "data": nombre}])

    tmp = os.path.abspath(os.path.join(a.salida, "tmp"))
    os.makedirs(tmp, exist_ok=True)
    memoria = os.path.join(tmp, "memoria.img")
    with open(memoria, "wb") as f:
        f.truncate(64 * 1024 * 1024)
    subprocess.run(["mkfs.vfat", "-F", "32", "-n", "PULSO-DIAG", memoria], check=True)

    serie_sock = os.path.join(tmp, "serie.sock")
    qmp_sock = os.path.join(tmp, "qmp.sock")
    kvm = os.access("/dev/kvm", os.R_OK | os.W_OK)
    cmd = ["qemu-system-x86_64", "-machine", "q35", "-m", "2560", "-smp", "2",
           "-accel", "kvm" if kvm else "tcg", "-cpu", "host" if kvm else "max",
           "-display", "none",
           "-nic", "user,model=virtio-net-pci",
           "-device", "qemu-xhci",
           "-drive", f"if=none,id=usb,format=raw,file={memoria}",
           "-device", "usb-storage,drive=usb",
           "-chardev", f"socket,id=s0,path={serie_sock},server=on,wait=on",
           "-serial", "chardev:s0",
           "-qmp", f"unix:{qmp_sock},server=on,wait=off", "-no-reboot"]
    cmd += ["-vga", "std"] if caso["carga"] == "uefi" else SIN_EDID
    if caso["carga"] == "ventoy":
        cmd += ["-drive", f"if=none,id=cargador,media=cdrom,readonly=on,file={cargador_ventoy(tmp)}",
                "-device", "ide-cd,drive=cargador,bus=ide.0,bootindex=0",
                "-drive", f"if=none,id=iso,format=raw,snapshot=on,file={a.iso}",
                "-device", "ide-hd,drive=iso,bus=ide.1"]
        menu = 12
    else:
        cmd += ["-cdrom", a.iso, "-boot", "d"]
        menu = 8
    if caso["carga"] == "uefi":
        codigo = f0_1.primero_que_exista(f0_1.OVMF_CODIGO)
        variables = f0_1.primero_que_exista(f0_1.OVMF_VARIABLES)
        if not comprobar(bool(codigo and variables), "OVMF está instalado"):
            return 1
        copia = os.path.join(tmp, "OVMF_VARS.fd")
        shutil.copy(variables, copia)
        cmd += ["-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={codigo}",
                "-drive", f"if=pflash,format=raw,unit=1,file={copia}"]
        menu = 15
    if caso["espera"] is not None:
        cmd += ["-fw_cfg", f"name=opt/pulso/espera,string={caso['espera']}"]
    print("QEMU:", " ".join(cmd), flush=True)
    qemu = subprocess.Popen(cmd, stdout=open(os.path.join(a.salida, "qemu.txt"), "w"),
                            stderr=subprocess.STDOUT)
    try:
        serie = f0_1.Serie(serie_sock, os.path.join(a.salida, "serie.log"))
        qmp = f0_1.Qmp(qmp_sock)
        time.sleep(menu)
        for _ in range(POSICION[modo]):
            tecla("down")
            time.sleep(0.5)
        captura("menu.png")
        tecla("ret")

        if not comprobar(serie.esperar(r"login:", 300) is not None, "la live llega a 'login:'"):
            captura("atascado.png")
            return 1
        serie.escribir("root\n")
        serie.esperar(r"[Pp]assword:", 30)
        serie.escribir("voidlinux\n")
        serie.esperar(r"# ", 30)
        serie.comando("dmesg -n 1; stty cols 200", 30)

        cmdline = serie.comando("cat /proc/cmdline") or ""
        comprobar(f"pulso.video={modo}" in cmdline and "ibt=off" in cmdline,
                  f"arrancó la entrada elegida ({cmdline.strip()})")

        # La ventana del informe: lo que Julián va a ver y fotografiar.
        archivo = f"/tmp/pulso-informe-{caso['informe']}.txt"
        texto = serie.comando(f"for i in $(seq 120); do [ -s {archivo} ] && break; sleep 2; done; "
                              f"sleep 3; cat {archivo}", 300) or ""
        print(f"--- {archivo}\n{texto}", flush=True)
        if not comprobar(bool(texto) and "No such file" not in texto,
                         f"XFCE abre con el informe ({os.path.basename(archivo)})"):
            print(serie.comando("cat /run/pulso-video/* /var/log/pulso-video/*.txt; "
                                "tail -n 40 /var/log/Xorg.0.log /var/log/lightdm/lightdm.log", 60), flush=True)
        for patron in caso["dice"]:
            comprobar(re.search(patron, texto) is not None, f"el informe dice «{patron}»")
        time.sleep(5)
        captura("informe.png")

        estado = serie.comando("ls /run/pulso-video; cat /proc/fb; ls /dev/dri /dev/fb0; "
                               "lsmod | awk '{print $1}' | tr '\\n' ' '") or ""
        print(f"--- estado\n{estado}", flush=True)
        comprobar("nouveau" not in estado, "nouveau no carga")

        if a.caso == "confirmar":
            comprobar("pedir" in estado, "pide confirmar la imagen")
            tecla("ret")
            time.sleep(5)
            confirmado = serie.comando("cat /run/pulso-video/confirmado; ls /run/pulso-video") or ""
            comprobar("si" in confirmado.split() and "basico" not in confirmado,
                      "Enter en la ventana confirma la imagen y no hay vuelta atrás")
            captura("confirmado.png")
            carga = serie.comando("modprobe nvidia 2>&1; dmesg | grep -i nvrm | tail -n 4") or ""
            print(f"--- nvidia\n{carga}", flush=True)
            comprobar("NVRM" in carga and "No such device" in carga,
                      "nvidia.ko se inserta en el kernel y solo se queja de que no hay tarjeta")
        elif a.caso == "ventoy-sin-nvidia":
            comprobar("pedir" not in estado, "sin NVIDIA no pide confirmar nada")
        elif caso["informe"].endswith("-volvio"):
            carga = serie.comando("for m in nvidia nvidia_modeset nvidia_drm nvidia_uvm; do "
                                  "modprobe -n -v $m | tail -n 1; done") or ""
            print(f"--- modprobe\n{carga}", flush=True)
            comprobar(carga.count("/bin/false") == 4,
                      "después de volver, nada puede cargar NVIDIA otra vez")

        # El guardado automático de los 60 s ya pasó o está por pasar; este
        # es además el pedido a mano, con todo lo anterior adentro.
        print(serie.comando("while [ $(cut -d. -f1 /proc/uptime) -lt 75 ]; do sleep 2; done; "
                            "/usr/local/libexec/pulso-diag ahora", 150), flush=True)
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
        pedidos = ["dmesg-ahora", "estado-ahora", "Xorg-ahora", "controlador-ahora",
                   f"pulso-informe-{caso['informe']}.txt"]
        if modo != "basico":
            pedidos.append("detalle.txt")
        faltan = [p for p in pedidos if p not in lista]
        solo = re.search(r"dmesg-\d+s\.txt", lista) is not None
        comprobar(f"{modo}-" in lista and not faltan and solo,
                  f"pulso-diag guardó solo y a pedido en la memoria (faltan: {faltan or 'ninguno'})")
        diag = os.path.join(a.salida, "memoria")
        os.makedirs(diag, exist_ok=True)
        subprocess.run(["mcopy", "-s", "-n", "-i", memoria, "::*", diag], check=False)
        shutil.rmtree(tmp, ignore_errors=True)
    return 1 if fallas else 0


if __name__ == "__main__":
    sys.exit(main())
