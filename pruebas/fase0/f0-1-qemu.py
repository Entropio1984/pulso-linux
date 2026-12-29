#!/usr/bin/env python3
"""F0-1: arranca la ISO de prueba en QEMU (BIOS o UEFI) y revisa la live.

La ISO de la fase 0 lleva console=ttyS0: el script espera el "login:" de
la consola serie, entra como root (clave voidlinux, la de void-mklive),
espera la sesión XFCE de LightDM y anota qué arrancó. Saca capturas de
pantalla por QMP (menú del cargador y escritorio).

Uso: f0-1-qemu.py --iso ISO --firmware bios|uefi --salida DIR
Deja en DIR: serie.log, cargador.png, escritorio.png, resultado.txt.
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

OVMF_CODIGO = ["/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_CODE.fd",
               "/usr/share/edk2/x64/OVMF_CODE.4m.fd"]
OVMF_VARIABLES = ["/usr/share/OVMF/OVMF_VARS_4M.fd", "/usr/share/OVMF/OVMF_VARS.fd",
                  "/usr/share/edk2/x64/OVMF_VARS.4m.fd"]


def primero_que_exista(rutas):
    for r in rutas:
        if os.path.exists(r):
            return r
    return None


class Serie:
    """Consola serie de QEMU por un socket UNIX, con registro completo."""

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
        self.s.settimeout(1.0)
        self.buf = ""
        # La consola serie entrega de a pocos bytes: una letra con acento
        # puede llegar partida en dos lecturas.
        self.decodificar = codecs.getincrementaldecoder("utf-8")(errors="replace").decode
        self.log = open(registro, "w", encoding="utf-8", errors="replace")

    def leer(self):
        try:
            datos = self.s.recv(65536)
        except socket.timeout:
            return False
        if not datos:
            raise EOFError("QEMU cerró la consola serie")
        texto = self.decodificar(datos)
        self.log.write(texto)
        self.log.flush()
        self.buf += texto
        return True

    def esperar(self, patron, segundos):
        """Espera una expresión regular; devuelve el texto hasta ella."""
        limite = time.time() + segundos
        rx = re.compile(patron)
        while time.time() < limite:
            m = rx.search(self.buf)
            if m:
                antes = self.buf[:m.end()]
                self.buf = self.buf[m.end():]
                return antes
            self.leer()
        return None

    def escribir(self, texto):
        self.s.sendall(texto.encode())

    def comando(self, orden, segundos=60):
        """Corre una orden en el shell de root y devuelve su salida."""
        marca = f"PULSO{int(time.time() * 1000) % 100000000}"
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
    def __init__(self, ruta):
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        for _ in range(100):
            try:
                self.s.connect(ruta)
                break
            except OSError:
                time.sleep(0.2)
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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--iso", required=True)
    ap.add_argument("--firmware", choices=["bios", "uefi"], required=True)
    ap.add_argument("--salida", required=True)
    ap.add_argument("--memoria", default="2048")
    a = ap.parse_args()

    os.makedirs(a.salida, exist_ok=True)
    resultado = open(os.path.join(a.salida, "resultado.txt"), "w", encoding="utf-8")
    fallas = 0

    def anotar(estado, texto):
        nonlocal fallas
        linea = f"{estado}: [{a.firmware}] {texto}"
        print(linea, flush=True)
        resultado.write(linea + "\n")
        resultado.flush()
        if estado == "NO PASA":
            fallas += 1
            print(f"::error title=F0-1 {a.firmware}::{texto}", flush=True)

    kvm = os.access("/dev/kvm", os.R_OK | os.W_OK)
    tmp = os.path.abspath(os.path.join(a.salida, "tmp"))
    os.makedirs(tmp, exist_ok=True)
    serie_sock = os.path.join(tmp, "serie.sock")
    qmp_sock = os.path.join(tmp, "qmp.sock")
    cmd = ["qemu-system-x86_64", "-machine", "q35", "-m", a.memoria, "-smp", "2",
           "-accel", "kvm" if kvm else "tcg", "-cpu", "host" if kvm else "max",
           "-cdrom", a.iso, "-boot", "d", "-vga", "std", "-display", "none",
           "-nic", "user,model=virtio-net-pci",
           "-chardev", f"socket,id=s0,path={serie_sock},server=on,wait=on",
           "-serial", "chardev:s0",
           "-qmp", f"unix:{qmp_sock},server=on,wait=off",
           "-no-reboot"]
    if a.firmware == "uefi":
        codigo = primero_que_exista(OVMF_CODIGO)
        variables = primero_que_exista(OVMF_VARIABLES)
        if not codigo or not variables:
            anotar("NO PASA", "no se encontró OVMF para arrancar en UEFI")
            return 1
        copia = os.path.join(tmp, "OVMF_VARS.fd")
        shutil.copy(variables, copia)
        cmd += ["-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={codigo}",
                "-drive", f"if=pflash,format=raw,unit=1,file={copia}"]
    print("QEMU:", " ".join(cmd), flush=True)
    print("KVM:", "sí" if kvm else "no (TCG, mucho más lento)", flush=True)
    qemu = subprocess.Popen(cmd, stdout=open(os.path.join(a.salida, "qemu.txt"), "w"),
                            stderr=subprocess.STDOUT)
    try:
        serie = Serie(serie_sock, os.path.join(a.salida, "serie.log"))
        inicio = time.time()
        qmp = Qmp(qmp_sock)
        # El menú del cargador espera 15 s antes de arrancar solo.
        time.sleep(6)
        qmp.captura(os.path.abspath(os.path.join(a.salida, "cargador.png")))

        espera = 300 if kvm else 1500
        if serie.esperar(r"login: ?$|login:\s*\Z", espera) is None and \
                serie.esperar(r"login:", 5) is None:
            anotar("NO PASA", f"la consola serie no llegó a 'login:' en {espera} s")
            qmp.captura(os.path.abspath(os.path.join(a.salida, "atascado.png")))
            return 1
        anotar("PASA", f"la live arrancó hasta 'login:' en {time.time() - inicio:.0f} s")

        serie.escribir("root\n")
        if serie.esperar(r"[Pp]assword:", 30) is None:
            anotar("NO PASA", "no apareció la pregunta de la clave de root")
            return 1
        serie.escribir("voidlinux\n")
        if serie.esperar(r"#\s*$|# ", 30) is None:
            anotar("NO PASA", "no se pudo entrar como root por la consola serie")
            return 1
        serie.comando("dmesg -n 1; stty cols 200", 30)

        fw = serie.comando("[ -d /sys/firmware/efi ] && echo UEFI || echo BIOS") or ""
        esperado = "UEFI" if a.firmware == "uefi" else "BIOS"
        if esperado in fw:
            anotar("PASA", f"el kernel ve firmware {esperado}")
        else:
            anotar("NO PASA", f"se esperaba {esperado} y el kernel ve '{fw}'")

        datos = {
            "kernel": "uname -r",
            "cmdline": "cat /proc/cmdline",
            "servicios": "sv status dbus elogind polkitd lightdm NetworkManager chronyd zramen earlyoom 2>&1",
            "memoria": "free -m",
            "zram": "cat /proc/swaps",
            "red": "nmcli -t -f STATE,CONNECTIVITY general 2>&1",
            "boot_grub": "ls -d /boot/grub 2>&1",
            "anon": "id anon",
            "paquetes": "xbps-query -l | wc -l",
            "idioma": "cat /etc/locale.conf 2>/dev/null; locale 2>&1 | head -n 2",
        }
        for clave, orden in datos.items():
            salida = serie.comando(orden) or "(sin respuesta)"
            print(f"--- {clave}\n{salida}", flush=True)
            resultado.write(f"DATO: [{a.firmware}] {clave}: {' | '.join(salida.splitlines())}\n")

        caidos = serie.comando("sv status dbus elogind polkitd lightdm NetworkManager | grep -v '^run:'") or ""
        if caidos.strip():
            anotar("NO PASA", f"servicios que no están corriendo: {' | '.join(caidos.splitlines())}")
        else:
            anotar("PASA", "dbus, elogind, polkitd, lightdm y NetworkManager corriendo")

        escritorio = serie.comando(
            "for i in $(seq 90); do pgrep -x xfce4-session >/dev/null && break; sleep 2; done; "
            "pgrep -a xfce4-session; pgrep -a Xorg | head -n 1; loginctl list-sessions --no-legend 2>&1",
            240) or ""
        print(f"--- escritorio\n{escritorio}", flush=True)
        if "xfce4-session" in escritorio:
            time.sleep(15)  # que termine de dibujar el panel
            qmp.captura(os.path.abspath(os.path.join(a.salida, "escritorio.png")))
            libre = serie.comando("free -m | awk '/^Mem:/ {print $3\" MiB usados de \"$2}'") or "?"
            anotar("PASA", f"LightDM entró solo a la sesión XFCE de anon ({libre} con el escritorio abierto)")
        else:
            qmp.captura(os.path.abspath(os.path.join(a.salida, "escritorio.png")))
            anotar("NO PASA", "la sesión XFCE no apareció en 3 minutos")

        serie.escribir("poweroff\n")
        try:
            qemu.wait(90)
        except subprocess.TimeoutExpired:
            pass
    except (EOFError, RuntimeError, OSError) as e:
        anotar("NO PASA", f"la prueba se cortó: {e}")
    finally:
        if qemu.poll() is None:
            qemu.kill()
        shutil.rmtree(tmp, ignore_errors=True)
    return 1 if fallas else 0


if __name__ == "__main__":
    sys.exit(main())
