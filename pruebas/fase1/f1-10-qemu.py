#!/usr/bin/env python3
"""F1-10, F1-11 y F1-12: Pulso se instala desde la ISO, y el equipo arranca.

Hace lo que haría una persona, con la misma ISO que se publica: la arranca,
abre el instalador, lee cada pantalla y hace clic. Después enciende el equipo
sin la memoria USB, entra con la cuenta que creó y corre
instalado/agente.sh, que mira por dentro cómo quedó todo (F1-11). La segunda
vez que lo enciende arranca otra cosa: el kernel de respaldo, el modo
gráfico seguro o Windows (F1-12).

Uso: f1-10-qemu.py --iso ARCHIVO --caso CASO --salida DIR
Deja en DIR: agente.log, las capturas y resultado.txt. Necesita
python3-pil, python3-numpy y tesseract-ocr; con Windows, además, lo que dice
instalado/windows.sh.
"""
import argparse
import os
import shutil
import subprocess
import sys
import time

import numpy as np
from PIL import Image

import maquina
import pantalla

AQUI = os.path.dirname(os.path.abspath(__file__))
# Entre todos pasan por los dos firmwares, los dos discos, con y sin cifrar, y
# los tres idiomas. DESPUES es lo que arranca la segunda vez: el kernel de
# respaldo, el otro modo de VIDEO, o Windows. El de respaldo lo pide el equipo
# antes de apagarse y es por una sola vez, como la fase 2 va a probar los
# kernels nuevos; los otros se eligen en el menú.
COMUN = {"firmware": "bios", "disco": "sata", "idioma": "es", "video": "normal", "cifrado": "no", "windows": "no"}
CASOS = {
    "bios": {"despues": "respaldo"},
    "bios-cifrado": {"idioma": "pt", "cifrado": "si", "despues": "video"},
    "uefi": {"firmware": "uefi", "disco": "nvme", "idioma": "en", "video": "seguro", "despues": "video"},
    # OLVIDA: el equipo pierde su lista de arranque, como tantos de los viejos.
    "uefi-cifrado": {"firmware": "uefi", "disco": "nvme", "cifrado": "si", "despues": "respaldo", "olvida": "si"},
    "windows-bios": {"windows": "si", "despues": "windows"},
    "windows-uefi": {"firmware": "uefi", "windows": "si", "despues": "windows"},
}
# Lo que dice cada pantalla del instalador, y lo que hay que tocar en ella.
TEXTOS = {
    "es": {"icono": "Instalar", "bienvenida": "Te damos la bienvenida al instalador", "siguiente": "Siguiente",
           "ubicacion": "Huso horario", "teclado": "Tipo de teclado",
           "particiones": "Elige un dispositivo de almacenamiento", "borrar": "Borrar el disco",
           "cifrar": "Cifrar sistema", "frase": "Contraseña de cifrado",
           "usuarios": "Cómo te llamas", "resumen": "Esto es un resumen", "instalar": "Instalar",
           "ahora": "Instalar ahora", "copiando": "Rendimiento para todos",
           "listo": "ya está instalado en este equipo", "fallo": "La instalación ha fallado", "hecho": "Hecho",
           "entrar": "Iniciar sesión",
           "avanzadas": "Opciones avanzadas para Pulso", "seguro": "modo gráfico seguro"},
    "en": {"icono": "Install", "bienvenida": "Welcome to the Pulso Linux installer", "siguiente": "Next",
           "ubicacion": "The system language will be set to", "teclado": "Keyboard model",
           "particiones": "Select storage device", "borrar": "Erase disk",
           "cifrar": "Encrypt system", "frase": "Passphrase",
           "usuarios": "What is your name", "resumen": "This is an overview", "instalar": "Install",
           "ahora": "Install Now", "copiando": "Performance for everyone",
           "listo": "is now installed on this computer", "fallo": "Installation Failed", "hecho": "Done",
           "entrar": "Log In",
           "avanzadas": "Advanced options for Pulso", "seguro": "normal graphics mode"},
    "pt": {"icono": "Instalar", "bienvenida": "Bem vindo ao instalador", "siguiente": "Próximo",
           "ubicacion": "Região", "teclado": "Modelo de teclado",
           "particiones": "Selecione o dispositivo de armazenamento", "borrar": "Apagar o disco",
           "cifrar": "Criptografar o sistema", "frase": "Senha de criptografia", "usuarios": "Qual é o seu nome",
           "resumen": "Este é um resumo", "instalar": "Instalar", "ahora": "Instalar Agora",
           "copiando": "Desempenho para todos", "listo": "já está instalado neste computador",
           "fallo": "A instalação falhou", "hecho": "Concluído", "entrar": "Iniciar sessão",
           "avanzadas": "Opções avançadas para Pulso", "seguro": "modo gráfico seguro"},
}
# Lo que se escribe, tecla por tecla: QEMU las llama por su lugar en un
# teclado de EE. UU. Llevan signos que en cada teclado están en otra parte: si
# no quedó el que se eligió, la clave no entra.
CUENTA = "anap"            # la que propone el instalador para "ana prueba"
CLAVES = {
    "es": ("clave-1234", [*"clave", "slash", *"1234"]),
    "en": ("clave/1234", [*"clave", "slash", *"1234"]),
    "pt": ("clave;1234", [*"clave", "slash", *"1234"]),
}
FRASES = {
    "es": ("pulso-ñ@2026", [*"pulso", "slash", "semicolon", ("alt_r", "q"), *"2026"]),
    "pt": ("pulso;ç2026", [*"pulso", "slash", "semicolon", *"2026"]),
}
MAX_PUNTOS = 14            # los que dibuja el campo de la clave
# Los límites, en segundos y con KVM.
ESCRITORIO = 120           # el escritorio o la pantalla de inicio, desde que se elige
PASO = 40                  # cada pantalla del instalador
INSTALAR = 900             # desde que empieza a copiar
SILENCIO = 180             # sin noticias de adentro


class Falla(Exception):
    """Sin esto no se puede seguir."""


def opciones_qemu(caso, tmp, disco):
    op = ["-m", "2048", "-vga", "std", "-nic", "none", "-device", "qemu-xhci", "-device", "usb-tablet",
          # Para conectar un disco con el equipo encendido.
          "-device", "pcie-root-port,id=libre",
          "-drive", f"if=none,id=disco,format=raw,cache=unsafe,discard=unmap,file={disco}",
          "-device", {"sata": "ide-hd,bus=ide.0,drive=disco,bootindex=2",
                      "nvme": "nvme,serial=pulso,drive=disco,bootindex=2"}[caso["disco"]]]
    if caso["windows"] == "si":
        # Windows deja la hora local en el reloj del equipo: aquí, la de Bogotá.
        op += ["-rtc", "base=" + time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(time.time() - 5 * 3600))]
    if caso["firmware"] == "uefi":
        op += maquina.uefi(tmp)
    return op


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--iso", required=True)
    ap.add_argument("--caso", choices=CASOS, required=True)
    ap.add_argument("--salida", required=True)
    a = ap.parse_args()
    caso = {**COMUN, **CASOS[a.caso]}
    dice, (clave, teclas_clave) = TEXTOS[caso["idioma"]], CLAVES[caso["idioma"]]
    frase, teclas_frase = FRASES.get(caso["idioma"], ("", [])) if caso["cifrado"] == "si" else ("", [])
    a.salida = os.path.abspath(a.salida)
    tmp = os.path.join(a.salida, "tmp")
    os.makedirs(tmp, exist_ok=True)
    disco, agente = f"{tmp}/disco.img", f"{tmp}/agente.img"
    resultado = maquina.Resultado("F1-10", a.caso, a.salida)
    kvm = maquina.hay_kvm()

    def comprobar(bien, texto):
        if not resultado.comprobar(bien, texto):
            raise Falla(texto)

    # --- La instalación ----------------------------------------------------------
    def instalar(equipo, en_pausa=False):
        """Pasa por todo el instalador. EN_PAUSA: Windows no está apagado, y
        tiene que detenerse en la pantalla de particiones."""
        idiomas = {"es": [], "en": [3], "pt": [4]}[caso["idioma"]]
        comprobar(equipo.menu(*idiomas, 1 if caso["video"] == "seguro" else 0)
                  and equipo.mirar.esperar(ESCRITORIO * equipo.lento, "otro", seguido=3, desde=equipo.elegido),
                  "la ISO llega al escritorio")
        equipo.mirar.terminar()
        p = maquina.Persona(equipo.qmp, f"{tmp}/pantalla.png", equipo.lento)
        siguiente = dice["siguiente"]

        def cifrar():
            if not p.tocar(dice["cifrar"], dice["frase"], PASO):
                return False
            equipo.qmp.escribir(["tab", *teclas_frase, "tab", *teclas_frase])
            time.sleep(equipo.lento)
            return True

        def cuenta():
            equipo.qmp.escribir([*"ana", "spc", *"prueba", "tab", "tab", "tab", *teclas_clave, "tab", *teclas_clave])
            time.sleep(equipo.lento)
            return p.tocar(siguiente, dice["resumen"], PASO)

        pasos = [("bienvenida", lambda: p.tocar(dice["icono"], dice["bienvenida"], 2 * PASO, veces=2, iconos=True)),
                 ("ubicacion", lambda: p.tocar(siguiente, dice["ubicacion"], PASO)),
                 ("teclado", lambda: p.tocar(siguiente, dice["teclado"], PASO)),
                 ("particiones", lambda: p.tocar(siguiente, dice["particiones"], PASO))]
        if caso["windows"] == "si":
            pasos += [("al-lado", lambda: p.tocar("Instalar al lado", "Elige la partición", PASO)),
                      # La única que se mide en GiB es la de Windows.
                      ("reducir", lambda: p.tocar("GiB NTFS", "se reducirá a", PASO))]
        else:
            pasos += [("borrar", lambda: p.tocar(dice["borrar"], dice["cifrar"], PASO))]
        if frase:
            pasos += [("cifrar", cifrar)]
        if en_pausa:
            pasos += [("en-pausa", lambda: p.tocar(siguiente, "Windows está en pausa", PASO))]
        else:
            pasos += [("usuarios", lambda: p.tocar(siguiente, dice["usuarios"], PASO)),
                      ("resumen", cuenta),
                      ("confirmar", lambda: p.tocar(dice["instalar"], dice["ahora"], PASO)),
                      ("copiando", lambda: p.tocar(dice["ahora"], dice["copiando"], PASO))]

        fotos = []

        def foto(nombre):
            fotos.append(equipo.captura(f"instalador/{len(fotos) + 1:02}-{nombre}"))
            maquina.juntar(fotos, equipo.ruta("instalador.jpg"))

        os.makedirs(equipo.ruta("instalador"), exist_ok=True)
        for nombre, hacer in pasos:
            bien = hacer()
            foto(nombre)
            if not bien:
                resultado.anotar("DATO", f"en la pantalla dice: {p.leer()}")
                if nombre == "bienvenida":
                    resultado.anotar("DATO", f"los íconos dicen: {p.leer(iconos=True)}; veces que se tocó: {p.veces}")
                comprobar(False, f"el instalador pasa por la pantalla \"{nombre}\"")
        if en_pausa:
            resultado.comprobar(True, "no cambia la partición de un Windows en pausa, y dice cómo apagarlo")
            return
        resultado.comprobar(True, "el instalador pasa por todas sus pantallas")
        empezo = time.time()
        while time.time() - empezo < INSTALAR * equipo.lento:
            escrito = p.leer()
            if (listo := maquina.donde(p.escrito, dice["listo"])) or maquina.donde(p.escrito, dice["fallo"]):
                break
            time.sleep(5)
        foto("fin")
        if not listo:
            resultado.anotar("DATO", f"en la pantalla dice: {escrito}")
        comprobar(listo, f"instala Pulso Linux (en {time.time() - empezo:.0f} s)")
        # Como en Persona.tocar: si el botón sigue ahí, el clic se perdió.
        salio, limite = False, time.time() + 90 * equipo.lento
        while not salio and time.time() < limite:
            if boton := maquina.donde(p.escrito, dice["hecho"]):
                p.clic(*boton[-1])
            try:
                equipo.qemu.wait(15 * equipo.lento)
                salio = True
            except subprocess.TimeoutExpired:
                try:
                    escrito = p.leer()
                except (OSError, ValueError):
                    pass  # se está cerrando
        if not salio:
            foto("sin-reiniciar")
            resultado.anotar("DATO", f"en la pantalla dice: {escrito}")
        resultado.comprobar(salio, "al terminar, el equipo se reinicia")

    def registro(equipo):
        """Lo último que anotó el instalador, para entender qué pasó."""
        maquina.disco_del_agente(agente, "/dev/vda", ["instalado/registro.sh"])
        equipo.qmp.orden("blockdev-add", **{"node-name": "agente", "driver": "raw", "read-only": True,
                                            "file": {"driver": "file", "filename": agente}})
        equipo.qmp.orden("device_add", driver="virtio-blk-pci", bus="libre", drive="agente", id="agente")
        if equipo.abrir_agente(caso["idioma"], "vda", "pulso", "pulso"):
            while (renglon := equipo.serie.esperar(r"\n", 20)) and renglon.strip() != "FIN":
                print(renglon.rstrip(), flush=True)

    def con_la_iso(nombre, **como):
        op = [*opciones_qemu(caso, tmp, disco), *maquina.memoria_usb(os.path.abspath(a.iso))]
        with maquina.Equipo(op, tmp, resultado, kvm, nombre) as equipo:
            try:
                instalar(equipo, **como)
            except Falla:
                registro(equipo)
                raise

    def como_root(guion, *resto, **opciones):
        subprocess.run([*(["sudo"] if os.geteuid() else []), "bash", f"{AQUI}/instalado/{guion}", *resto], **opciones)

    def disco_windows(que):
        como_root("windows.sh", que, disco, check=True)

    # --- El equipo instalado -----------------------------------------------------
    def desbloquear(equipo, animacion):
        """Escribe la clave del disco cuando la piden."""
        if animacion:
            comprobar(equipo.mirar.esperar(ESCRITORIO * equipo.lento, "luks", seguido=1, desde=equipo.elegido),
                      "la animación pide la clave del disco")
        else:
            limite = time.time() + ESCRITORIO * equipo.lento
            while "Enter passphrase" not in maquina.leer(equipo.captura("clave")) and time.time() < limite:
                time.sleep(1)
        equipo.qmp.escribir(teclas_frase)
        time.sleep(equipo.lento)
        foto = equipo.captura("clave")
        if animacion:
            with Image.open(foto) as im:
                puntos = pantalla.contar_puntos(np.asarray(im.convert("RGB")))
            resultado.comprobar(puntos == min(len(teclas_frase), MAX_PUNTOS),
                                f"el campo de la clave muestra un punto por tecla ({puntos})")
        equipo.qmp.teclas("ret")

    def entrar(vez, entrada, video, kernel="nuevo", mirar="", proxima=""):
        """Enciende el equipo, elige ENTRADA en el menú (nada: deja que arranque
        solo), entra con la cuenta y abre el agente."""
        maquina.disco_del_agente(agente, "/dev/vda", ["comun.sh", "en-sesion.py", "instalado/agente.sh"],
                                 IDIOMA=caso["idioma"], CUENTA=CUENTA, CIFRADO=caso["cifrado"], WINDOWS=caso["windows"],
                                 VIDEO=video, KERNEL=kernel, MIRAR=mirar, VEZ=vez, DESPUES=proxima,
                                 HORA=int(time.time()), CLAVE=clave, FRASE=frase or clave, PROGRAMAS=programas())
        op = [*opciones_qemu(caso, tmp, disco), "-drive", f"if=virtio,format=raw,readonly=on,file={agente}"]
        with maquina.Equipo(op, tmp, resultado, kvm, f"{vez}-") as equipo:
            if not equipo.menu(*entrada):
                raise Falla("sin menú")
            if mirar:
                menu = maquina.renglones(equipo.ruta("menu.png"))
                for texto in (dice["avanzadas"], dice["seguro"], *(["Windows"] if caso["windows"] == "si" else [])):
                    resultado.comprobar(maquina.donde(menu, texto), f"el menú tiene la entrada \"{texto}\"")
            animacion = video == "normal" or caso["firmware"] == "uefi"
            if frase:
                desbloquear(equipo, animacion)
            comprobar(equipo.arranca("la pantalla de inicio", ESCRITORIO, animacion), "el equipo instalado arranca")
            p = maquina.Persona(equipo.qmp, f"{tmp}/pantalla.png", equipo.lento)
            resultado.comprobar(p.esperar([dice["entrar"]], 15), f"la pantalla de inicio dice \"{dice['entrar']}\"")
            equipo.qmp.escribir([*teclas_clave, "ret"])
            time.sleep(5 * equipo.lento)
            if equipo.abrir_agente(caso["idioma"], "vda", CUENTA, teclas_clave, pide_clave=True):
                equipo.escuchar(SILENCIO)

    def programas():
        with open(os.path.join(AQUI, "../../iso/ligera.txt"), encoding="utf-8") as f:
            return " ".join(r.strip() for r in f if r.strip() and not r.startswith("#"))

    def windows():
        """El Windows de mentira sigue arrancando, ahora desde el menú. En UEFI
        lo que escribe sale por el puerto serie y no se ve: la pantalla queda
        en el modo gráfico del menú, donde un Windows de verdad dibuja."""
        with maquina.Equipo(opciones_qemu(caso, tmp, disco), tmp, resultado, kvm, "3-") as equipo:
            if equipo.menu(3):
                limite, texto = time.time() + 30 * equipo.lento, "not a bootable disk"
                while not (esta := bool(equipo.serie.esperar(texto, 1))
                           or texto in maquina.leer(equipo.captura("windows"))) and time.time() < limite:
                    pass
                resultado.comprobar(esta, "desde el menú se abre Windows")

    print("KVM:", "sí" if kvm else "no (mucho más lento)", flush=True)
    try:
        subprocess.run(["truncate", "-s", "24G", disco], check=True)
        if caso["windows"] == "si":
            disco_windows(caso["firmware"])
            if caso["firmware"] == "bios":
                con_la_iso("0-", en_pausa=True)
            disco_windows("apagar")
        con_la_iso("1-")
        # El de respaldo es la segunda entrada de "Opciones avanzadas".
        entrar(2, [0], caso["video"], mirar="todo", proxima="1>1" if caso["despues"] == "respaldo" else "")
        if caso.get("olvida"):
            os.remove(f"{tmp}/OVMF_VARS.fd")
        if caso["despues"] == "windows":
            windows()
        elif caso["despues"] == "video":
            entrar(3, [2], "normal" if caso["video"] == "seguro" else "seguro")
        else:
            entrar(3, [], caso["video"], "viejo")
    except Falla:
        pass
    except (EOFError, RuntimeError, OSError, subprocess.CalledProcessError) as e:
        resultado.anotar("NO PASA", f"la prueba se cortó: {e}")
    finally:
        if resultado.fallas:
            como_root("por-fuera.sh", disco, frase, stderr=subprocess.STDOUT)
        shutil.rmtree(tmp, ignore_errors=True)
    return 1 if resultado.fallas else 0


if __name__ == "__main__":
    sys.exit(main())
