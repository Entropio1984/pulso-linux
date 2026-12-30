#!/usr/bin/env python3
"""F1-6: qué pesa la ISO Ligera, en Markdown.

Lee lo que dejó iso/construir.sh en la carpeta del informe y la lista de
programas por grupos (iso/ligera.txt). Termina mal si la ISO pasa del
límite, o si quitar pulso-live al instalar se llevaría un programa de la
persona.

Para cada grupo calcula lo que agrega por sí solo: los paquetes que
dejarían de instalarse sin él. Los tamaños comprimidos son una estimación:
se reparte el de la SquashFS en proporción al tamaño instalado.
"""
import argparse
import glob
import os
import plistlib
import re
import sys

MIB = 1024 * 1024


def leer(ruta, defecto=None):
    try:
        with open(ruta, encoding="utf-8") as f:
            return f.read().strip()
    except OSError:
        return defecto


def grupos_de(ruta):
    grupos, actual = {}, "Sin grupo"
    with open(ruta, encoding="utf-8") as f:
        for linea in f:
            if linea.startswith("## "):
                actual = linea[3:].strip()
                grupos.setdefault(actual, [])
                continue
            linea = linea.split("#", 1)[0]
            for p in linea.split():
                grupos.setdefault(actual, []).append(p)
    return grupos


def nombre_de_patron(patron):
    """'foo>=1.0_1' -> 'foo'; 'foo-1.2_3' -> 'foo'; 'foo' -> 'foo'."""
    m = re.match(r"^([^<>=]+?)[<>=]", patron)
    if m:
        return m.group(1)
    m = re.match(r"^(.+)-[^-]*[0-9][^-]*_[0-9]+$", patron)
    if m:
        return m.group(1)
    return patron


def carpetas_initrd(ruta):
    """Suma el listado de lsinitrd por carpeta: firmware por fabricante,
    módulos por subsistema y el resto por los dos primeros niveles.
    Los tamaños son los de dentro del initrd, sin comprimir."""
    sumas = {}
    with open(ruta, encoding="utf-8", errors="replace") as f:
        for linea in f:
            c = linea.split(None, 8)
            if len(c) < 9 or not c[0].startswith("-") or not c[4].isdigit():
                continue
            nombre = c[8].strip()
            p = nombre.split("/")
            if nombre.startswith("usr/lib/firmware/"):
                clave = "/".join(p[:4]) if len(p) > 4 else "usr/lib/firmware (sueltos)"
            elif nombre.startswith("usr/lib/modules/") and len(p) > 7:
                clave = "módulos " + "/".join(p[5:7])
            else:
                clave = "/".join(p[:2])
            sumas[clave] = sumas.get(clave, 0) + int(c[4])
    return sumas


def tabla(titulo, columnas, filas):
    print(f"\n### {titulo}\n")
    print("| " + " | ".join(columnas) + " |")
    print("|" + "|".join("---" if i == 0 else "---:" for i in range(len(columnas))) + "|")
    for fila in filas:
        print("| " + " | ".join(str(c) for c in fila) + " |")


def mib(b, decimales=0):
    return f"{b / MIB:,.{decimales}f}"


def dry_run(ruta, acciones):
    """Lo que dice xbps que haría: {paquete: (instalado, por bajar)}."""
    filas = {}
    for linea in leer(ruta, "").splitlines():
        c = linea.split()
        if len(c) >= 6 and c[1] in acciones and c[4].isdigit() and c[5].isdigit():
            filas[nombre_de_patron(c[0])] = (int(c[4]), int(c[5]))
    return filas


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--informe", required=True)
    ap.add_argument("--programas", required=True)
    ap.add_argument("--limite", type=int, required=True)
    a = ap.parse_args()
    informe = lambda nombre: os.path.join(a.informe, nombre)

    with open(glob.glob(informe("pkgdb-*.plist"))[0], "rb") as f:
        pkgdb = plistlib.load(f)
    paquetes = {k: v for k, v in pkgdb.items() if isinstance(v, dict) and "pkgver" in v}
    tamanos = {k: int(v) for k, v in (linea.split() for linea in leer(informe("tamanos.txt")).splitlines())}

    provee = {}
    for nombre, d in paquetes.items():
        for v in d.get("provides", []) or []:
            provee.setdefault(nombre_de_patron(v), nombre)

    def resolver(patron):
        n = nombre_de_patron(patron)
        return n if n in paquetes else provee.get(n)

    deps = {nombre: {r for r in map(resolver, d.get("run_depends", []) or []) if r}
            for nombre, d in paquetes.items()}

    def alcanzables(raices):
        vistos, pila = set(), [r for r in raices if r in paquetes]
        while pila:
            p = pila.pop()
            if p not in vistos:
                vistos.add(p)
                pila.extend(deps.get(p, ()))
        return vistos

    def tam(conjunto):
        return sum(int(paquetes[p].get("installed_size", 0)) for p in conjunto)

    grupos = grupos_de(a.programas)
    pedidos = {p for lista in grupos.values() for p in lista}
    for p in ("base-system", "pulso-desktop-xfce", "pulso-live"):
        grupos[p] = [p]
    todos = alcanzables(p for lista in grupos.values() for p in lista)
    proporcion = tamanos["squashfs"] / tam(todos)
    fallas = []

    iso = tamanos["iso"]
    print("## F1-6: tamaño de la ISO Ligera\n")
    print(f"- ISO: **{mib(iso)} MiB** de {mib(a.limite)}; quedan {mib(a.limite - iso)}.")
    print(f"- El sistema: {mib(tamanos['squashfs'])} MiB comprimido, {mib(tamanos['raiz'])} "
          f"instalado, {len(paquetes)} paquetes.")
    print(f"- Lo que lee el menú para arrancar: kernel de {mib(tamanos['vmlinuz'])} MiB e "
          f"initramfs de {mib(tamanos['initrd'])}.")
    if iso > a.limite:
        fallas.append(f"la ISO pesa {mib(iso)} MiB y el límite es de {mib(a.limite)}")

    filas = []
    for g, lista in grupos.items():
        sin = alcanzables(p for h, otra in grupos.items() if h != g for p in otra)
        propios = todos - sin
        filas.append((tam(propios), g, len(propios)))
    compartido = tam(todos) - sum(f[0] for f in filas)
    tabla("Lo que agrega cada grupo por sí solo",
          ("Grupo", "Paquetes", "Instalado (MiB)", "Comprimido, estimado (MiB)"),
          [(g, n, mib(t), mib(t * proporcion)) for t, g, n in sorted(filas, reverse=True)]
          + [("Compartido entre grupos", "", mib(compartido), mib(compartido * proporcion))])

    filas = []
    for ruta in sorted(glob.glob(informe("agregaria-*.txt"))):
        hace_falta = dry_run(ruta, ("install", "update"))
        filas.append((os.path.basename(ruta)[len("agregaria-"):-len(".txt")], len(hace_falta),
                      mib(sum(t[0] for t in hace_falta.values())),
                      mib(sum(t[1] for t in hace_falta.values()), 1)))
    tabla("Lo que agregaría lo que todavía no va",
          ("Qué", "Paquetes", "Instalado (MiB)", "Para bajar (MiB)"), filas)

    # Lo que se va al terminar de instalar, con pulso-live.
    se_va = {nombre_de_patron(linea.split()[0]) for linea in leer(informe("se-va.txt"), "").splitlines()
             if len(linea.split()) > 1 and linea.split()[1] == "remove"}
    print(f"\nAl instalar se van con pulso-live {len(se_va)} paquetes, {mib(tam(se_va & set(paquetes)))} "
          f"MiB: {', '.join(sorted(se_va))}.")
    if "pulso-live" not in se_va:
        fallas.append("xbps no pudo decir qué se va con pulso-live")
    perdidos = se_va & (pedidos | alcanzables(["base-system", "pulso-desktop-xfce"]))
    if perdidos:
        fallas.append(f"con pulso-live se irían programas de la persona: {', '.join(sorted(perdidos))}")
    faltan = sorted(p for p in pedidos if p not in paquetes)
    if faltan:
        fallas.append(f"no quedaron instalados: {', '.join(faltan)}")

    inversas = {}
    for p, ds in deps.items():
        for d in ds:
            inversas.setdefault(d, set()).add(p)

    def corta(nombres, n=3):
        nombres = sorted(nombres)
        return (", ".join(nombres[:n]) or "—") + (f" (+{len(nombres) - n})" if len(nombres) > n else "")

    tabla("Los 25 paquetes más grandes", ("Paquete", "Instalado (MiB)", "Depende de él"),
          [(paquetes[n]["pkgver"], mib(int(paquetes[n].get("installed_size", 0)), 1),
            corta(inversas.get(n, ())))
           for n in sorted(todos, key=lambda p: -int(paquetes[p].get("installed_size", 0)))[:25]])
    tabla("Firmware, las 15 carpetas más grandes", ("Carpeta", "MiB"),
          [reversed(linea.split(None, 1)) for linea in leer(informe("firmware.txt"), "").splitlines()[:15]])
    tabla("Dentro del initramfs, sin comprimir", ("Carpeta", "MiB"),
          [(clave, mib(b, 1)) for clave, b in
           sorted(carpetas_initrd(informe("initrd-lista.txt")).items(), key=lambda kv: -kv[1])[:15]])

    print()
    for f in fallas:
        print(f"**NO PASA:** {f}.")
        print(f"::error title=F1-6::{f}", file=sys.stderr)
    return 1 if fallas else 0


if __name__ == "__main__":
    sys.exit(main())
