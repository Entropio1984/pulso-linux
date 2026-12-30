#!/usr/bin/env python3
"""Compara los ajustes de XFCE que trae Pulso con los que ve una sesión.

Uso (dentro de la sesión): ajustes.py CARPETA_DE_XML [CANAL/RUTA=VALOR ...]
  CARPETA_DE_XML  /etc/xdg/pulso/xfce4/xfconf/xfce-perchannel-xml
  CANAL/RUTA=...  lo que la persona cambió: ahí se espera ese valor
Escribe una línea por diferencia y termina en 1 si hay alguna.
"""
import os
import subprocess
import sys
import xml.etree.ElementTree as ET


def esperados(nodo, ruta):
    """(ruta, valor) de cada ajuste; un arreglo es una lista."""
    for p in nodo.findall("property"):
        r, tipo = f"{ruta}/{p.get('name')}", p.get("type")
        if tipo == "array":
            yield r, [v.get("value") for v in p.findall("value")]
        elif tipo != "empty":
            yield r, p.get("value")
        yield from esperados(p, r)


def leer(canal, ruta):
    r = subprocess.run(["xfconf-query", "-c", canal, "-p", ruta], capture_output=True, text=True, check=False)
    if r.returncode:
        return None
    lineas = r.stdout.rstrip("\n").split("\n")
    # "Value is an array with 3 items:" (traducido), una línea vacía y uno por línea.
    if len(lineas) > 1 and lineas[1] == "":
        return lineas[2:]
    return r.stdout.rstrip("\n")


def igual(ruta, a, b):
    if ruta.endswith("/items"):
        # Los lanzadores de la barra: XFCE los copia a la cuenta con otro nombre.
        return isinstance(b, list) and len(a) == len(b) and all(x.endswith(".desktop") for x in b)
    if isinstance(a, list) or isinstance(b, list):
        return a == b
    if a == b:
        return True
    try:
        return abs(float(a) - float(b)) < 1e-6
    except (TypeError, ValueError):
        return False


def main():
    carpeta = sys.argv[1]
    cambios = dict(c.split("=", 1) for c in sys.argv[2:])
    total = distintos = 0
    for a in sorted(os.listdir(carpeta)):
        raiz = ET.parse(os.path.join(carpeta, a)).getroot()
        canal = raiz.get("name")
        for ruta, valor in esperados(raiz, ""):
            valor = cambios.pop(canal + ruta, valor)
            hay = leer(canal, ruta)
            total += 1
            if not igual(ruta, valor, hay):
                distintos += 1
                print(f"{canal}{ruta}: se esperaba {valor} y la sesión ve {hay}")
    for c in cambios:
        print(f"{c}: no es un ajuste de Pulso")
        distintos += 1
    print(f"{total} ajustes, {distintos} distintos")
    return 1 if distintos else 0


if __name__ == "__main__":
    sys.exit(main())
