#!/usr/bin/env python3
"""pulsoextras (prototipo de la fase 0, notas 1.1 y 1.3).

Llama a pulso-install --post-copia con el idioma y el teclado elegidos
y lee su salida línea por línea. Las líneas con la forma

    PULSO-PROGRESO 45 Preparando el controlador de la tarjeta gráfica

mueven la barra (setprogress) y cambian su texto (pretty_status_message).
Nunca hace retroceder la barra. El resto de la salida va al registro de
Calamares.

Configuración (pulsoextras.conf):
- programa: lo que se ejecuta, con la raíz del destino, el idioma y el
  teclado como argumentos.
- idioma, teclado: valores si no está la elección de las pantallas
  (localeConf en Global Storage; KEYMAP en el /etc/vconsole.conf que
  dejó el módulo keyboard).
- preparado: (solo CI) carpeta que se copia a /tmp/pulso-prueba del
  destino antes de empezar.
"""
import os
import shutil
import subprocess

import libcalamares

estado = "Configurando Pulso Linux"


def pretty_name():
    return "Configurando Pulso Linux"


def pretty_status_message():
    return estado


def idioma_elegido(conf):
    """LANG elegido en la pantalla de idioma; si no está, el del .conf.
    Nunca el ${LANG} del proceso, que es el idioma del instalador."""
    gs = libcalamares.globalstorage
    if gs.contains("localeConf"):
        lang = (gs.value("localeConf") or {}).get("LANG")
        if lang:
            return lang, "Global Storage (localeConf)"
    return conf.get("idioma", "es_ES.UTF-8"), "pulsoextras.conf"


def teclado_elegido(conf, raiz):
    """Mapa de la consola que escribió el módulo keyboard en el destino
    (lo saca de la distribución elegida); si no está, el del .conf."""
    try:
        with open(os.path.join(raiz, "etc", "vconsole.conf"), encoding="utf-8") as f:
            for linea in f:
                if linea.startswith("KEYMAP="):
                    mapa = linea.split("=", 1)[1].strip().strip('"')
                    if mapa:
                        return mapa, "/etc/vconsole.conf del módulo keyboard"
    except OSError:
        pass
    return conf.get("teclado", "la-latin1"), "pulsoextras.conf"


def run():
    global estado
    conf = libcalamares.job.configuration
    raiz = libcalamares.globalstorage.value("rootMountPoint")
    if not raiz or not os.path.isdir(raiz):
        return ("No se encontró el sistema copiado", "rootMountPoint no está en Global Storage.")
    idioma, origen = idioma_elegido(conf)
    teclado, origen_teclado = teclado_elegido(conf, raiz)
    libcalamares.utils.debug("pulsoextras: idioma {} (de {}), teclado {} (de {})".format(
        idioma, origen, teclado, origen_teclado))

    preparado = conf.get("preparado")
    if preparado:
        shutil.copytree(preparado, os.path.join(raiz, "tmp", "pulso-prueba"), dirs_exist_ok=True)

    orden = [conf["programa"], raiz, idioma, teclado]
    libcalamares.utils.debug("pulsoextras: " + " ".join(orden))
    proc = subprocess.Popen(orden, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    avance = 0.0
    for crudo in proc.stdout:
        linea = crudo.decode("utf-8", "replace").rstrip("\n")
        libcalamares.utils.debug("post-copia: " + linea)
        if not linea.startswith("PULSO-PROGRESO "):
            continue
        partes = linea.split(" ", 2)
        try:
            valor = float(partes[1]) / 100
        except (IndexError, ValueError):
            continue
        if len(partes) > 2 and partes[2].strip():
            estado = partes[2].strip()
        avance = max(avance, min(max(valor, 0.0), 1.0))
        libcalamares.job.setprogress(avance)
    codigo = proc.wait()
    if codigo != 0:
        return ("No se pudo terminar la configuración de Pulso Linux",
                "pulso-install --post-copia terminó con el código {}. "
                "El registro de la instalación tiene el detalle.".format(codigo))
    return None
