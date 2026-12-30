#!/usr/bin/env python3
"""pulsoextras: todo lo que es de Pulso en una instalación, después de copiar
la imagen al disco.

El trabajo lo hace "pulso-install --post-copia", el mismo que usa el
instalador de texto. Aquí se le pasa lo que la persona eligió en las
pantallas, y se lee lo que va diciendo: los renglones

    PULSO-PROGRESO 45 Preparando el arranque

mueven la barra y cambian su texto, y PULSO-ERROR dice por qué no se pudo
seguir. Todo va al registro.
"""
import os
import subprocess

import libcalamares

estado = ""


def pretty_name():
    return "Pulso Linux"


def pretty_status_message():
    return estado or pretty_name()


def teclado(raiz):
    """El mapa de la consola que dejó el módulo keyboard, que lo saca de la
    distribución elegida."""
    try:
        with open(os.path.join(raiz, "etc/vconsole.conf"), encoding="utf-8") as f:
            for linea in f:
                if linea.startswith("KEYMAP="):
                    return linea.split("=", 1)[1].strip().strip('"')
    except OSError:
        pass
    return ""


def run():
    global estado
    gs = libcalamares.globalstorage
    raiz = gs.value("rootMountPoint")
    idiomas = gs.value("localeConf")
    # En el idioma que se ve en las pantallas, que puede no ser el que se
    # eligió para el sistema.
    pantalla = (libcalamares.utils.gettext_languages() or ["es"])[0]
    # En un equipo con BIOS, dónde va el menú de arranque. No está si se pidió
    # no instalarlo.
    menu = gs.value("bootLoader") if gs.contains("bootLoader") else None
    orden = ["pulso-install", "--post-copia", raiz, idiomas["LANG"], teclado(raiz), idiomas["LC_TIME"],
             (menu or {}).get("installPath") or ""]
    libcalamares.utils.debug("pulsoextras: " + " ".join(orden))
    proc = subprocess.Popen(orden, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            env={**os.environ, "LC_ALL": pantalla + ".UTF-8"})
    error = "pulso-install --post-copia"
    ultimos = []
    for crudo in proc.stdout:
        linea = crudo.decode("utf-8", "replace").rstrip()
        libcalamares.utils.debug("post-copia: " + linea)
        clase, _, resto = linea.partition(" ")
        if clase == "PULSO-PROGRESO":
            numero, _, estado = resto.partition(" ")
            libcalamares.job.setprogress(int(numero) / 100)
        elif clase == "PULSO-ERROR":
            error = resto
        else:
            ultimos = (ultimos + [linea])[-5:]
    if proc.wait() != 0:
        return (error, "\n".join(ultimos))
    return None
