#!/usr/bin/env python3
"""Arma el tema de iconos "Pulso" a partir de elementary-xfce.

Las carpetas, que allá son beige, toman el azul de la marca. Los SVG de
tamaño fijo pasan a PNG, como en elementary-xfce: un equipo viejo los
abre más rápido. Los simbólicos y las animaciones por cuadros se quedan
en SVG, que es como los pide GTK.

Uso: iconos.py CARPETA_DE_ELEMENTARY_XFCE DESTINO
"""
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys

# beige -> azul (los cuatro tonos con que se dibujan las carpetas)
COLORES = {"#efdfc4": "#7ab8ff", "#e7c591": "#2f74f0", "#987124": "#173b94", "#7e5514": "#143182"}
AZULES = re.compile(
    r"^(folder|user-home|user-bookmarks|inode-directory|gtk-directory|library-music|playlist-queue)")
QUEDA_SVG = re.compile(r"/symbolic/|-symbolic(-rtl)?\.svg$|/animations/.*process-")


def en_png(ruta):
    """La misma ruta, terminada en .png si ese icono se convierte."""
    if ruta.endswith(".svg") and not QUEDA_SVG.search("/" + ruta):
        return ruta[:-4] + ".png"
    return ruta


def dibujar(svg, destino):
    subprocess.run(["rsvg-convert", "-o", destino], input=svg, check=True)


def main():
    origen, destino = sys.argv[1:]
    azules, tareas = 0, []
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as grupo:
        for carpeta, _, nombres in os.walk(origen):
            rel = os.path.relpath(carpeta, origen)
            if rel == ".":
                continue
            os.makedirs(os.path.join(destino, rel), exist_ok=True)
            for n in sorted(nombres):
                de, a = os.path.join(carpeta, n), os.path.join(destino, en_png(os.path.join(rel, n)))
                if os.path.islink(de):
                    apunta = os.path.normpath(os.path.join(rel, os.readlink(de)))
                    os.symlink(os.path.relpath(en_png(apunta), rel), a)
                    continue
                if not n.endswith(".svg"):
                    shutil.copyfile(de, a)
                    continue
                with open(de, "rb") as f:
                    svg = f.read()
                if rel.startswith("places/") and AZULES.match(n):
                    nuevo = re.sub(rb"#[0-9a-fA-F]{6}",
                                   lambda m: COLORES.get(m[0].decode().lower(), m[0].decode()).encode(), svg)
                    azules += nuevo != svg
                    svg = nuevo
                if a.endswith(".png"):
                    tareas.append(grupo.submit(dibujar, svg, a))
                else:
                    with open(a, "wb") as f:
                        f.write(svg)
        for t in tareas:
            t.result()

    with open(os.path.join(origen, "index.theme"), encoding="utf-8") as f:
        indice = f.read()
    for de, a in (("Name=elementary Xfce", "Name=Pulso"),
                  ("Comment=Smooth modern theme for Xfce", "Comment=Pulso Linux (elementary-xfce)"),
                  ("Inherits=hicolor", "Inherits=Adwaita,hicolor")):
        if indice.count(de + "\n") != 1:
            sys.exit(f"index.theme cambió: no está '{de}'")
        indice = indice.replace(de + "\n", a + "\n")
    with open(os.path.join(destino, "index.theme"), "w", encoding="utf-8") as f:
        f.write(indice)

    rotos = [os.path.join(c, n) for c, _, ns in os.walk(destino) for n in ns if not os.path.exists(os.path.join(c, n))]
    if rotos or not azules:
        sys.exit(f"enlaces rotos: {rotos[:10]}; carpetas en azul: {azules}")
    print(f"{len(tareas)} iconos en PNG, {azules} carpetas en azul")


if __name__ == "__main__":
    main()
