#!/usr/bin/env python3
"""Resumen de tamaños de la ISO de prueba (F0-15), en Markdown.

Lee lo que dejaron iso/construir.sh e iso/analizar-rootfs.sh en el
directorio del informe (base de datos de paquetes de la live, tamaños de
la ISO y de la SquashFS, comparación de compresores) y la lista de
paquetes por grupos (iso/paquetes-ligera.txt).

Para cada grupo calcula lo que agrega por sí solo: los paquetes que
dejarían de instalarse si se quitara el grupo (los que solo él trae,
directa o indirectamente). Es lo que se ahorraría al sacarlo de la
Ligera. Los tamaños comprimidos de cada grupo son una estimación: se
reparte el tamaño real de la SquashFS en proporción al tamaño instalado.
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
    try:
        f = open(ruta, encoding="utf-8", errors="replace")
    except OSError:
        return None
    sumas = {}
    with f:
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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--informe", required=True)
    ap.add_argument("--paquetes", required=True)
    ap.add_argument("--limite", type=int, required=True)
    a = ap.parse_args()

    bases = glob.glob(os.path.join(a.informe, "pkgdb-*.plist"))
    if not bases:
        print("No está la base de datos de paquetes de la live.")
        return 1
    with open(bases[0], "rb") as f:
        pkgdb = plistlib.load(f)
    paquetes = {k: v for k, v in pkgdb.items() if isinstance(v, dict) and "pkgver" in v}

    provee = {}
    for nombre, d in paquetes.items():
        for v in d.get("provides", []) or []:
            provee.setdefault(nombre_de_patron(v), nombre)

    def resolver(patron):
        n = nombre_de_patron(patron)
        if n in paquetes:
            return n
        return provee.get(n)

    deps = {}
    for nombre, d in paquetes.items():
        deps[nombre] = {r for r in (resolver(p) for p in d.get("run_depends", []) or []) if r}

    def alcanzables(raices):
        vistos, pila = set(), [r for r in raices if r in paquetes]
        while pila:
            p = pila.pop()
            if p in vistos:
                continue
            vistos.add(p)
            pila.extend(deps.get(p, ()))
        return vistos

    def tam(conjunto):
        return sum(int(paquetes[p].get("installed_size", 0)) for p in conjunto)

    grupos = grupos_de(a.paquetes)
    pedidos = {p for lista in grupos.values() for p in lista}
    # Raíces: lo instalado a pedido (no como dependencia). Lo que no está
    # en la lista lo agregó void-mklive (base-system, linux, initramfs).
    raices = {n for n, d in paquetes.items() if not d.get("automatic-install", False)}
    grupos_raiz = dict(grupos)
    grupos_raiz["Base de void-mklive (base-system, linux, initramfs)"] = sorted(raices - pedidos)
    todos = alcanzables(raices)
    total_instalado = tam(todos)

    iso = int(leer(os.path.join(a.informe, "tamano-iso.txt"), "0"))
    sqfs = int(leer(os.path.join(a.informe, "tamano-squashfs.txt"), "0"))
    raiz = int(leer(os.path.join(a.informe, "tamano-rootfs.txt"), "0"))
    proporcion = sqfs / total_instalado if total_instalado else 0

    print("## F0-15: tamaño de la ISO de prueba (candidata a Ligera)\n")
    estado = "dentro" if iso <= a.limite else "**fuera**"
    print(f"- ISO: **{iso / MIB:,.0f} MiB**, {estado} del presupuesto de "
          f"{a.limite / MIB:,.0f} MiB (margen {(a.limite - iso) / MIB:,.0f} MiB).")
    print(f"- SquashFS (zstd): {sqfs / MIB:,.0f} MiB; raíz sin comprimir: "
          f"{raiz / MIB:,.0f} MiB; {len(paquetes)} paquetes instalados.")
    comps = leer(os.path.join(a.informe, "compresores.txt"), "")
    if comps:
        medidas = {}
        for linea in comps.splitlines():
            c, b, s = linea.split()
            medidas[c] = (int(b), int(s))
        if "zstd" in medidas and "xz" in medidas:
            z, x = medidas["zstd"][0], medidas["xz"][0]
            print(f"- Misma raíz recomprimida: zstd {z / MIB:,.0f} MiB "
                  f"({medidas['zstd'][1]} s), xz {x / MIB:,.0f} MiB "
                  f"({medidas['xz'][1]} s); xz ahorraría {(z - x) / MIB:,.0f} MiB.")
    segs = leer(os.path.join(a.informe, "segundos-mklive.txt"))
    if segs:
        print(f"- void-mklive tardó {int(segs) // 60} min {int(segs) % 60} s.")

    print("\n### Lo que agrega cada grupo por sí solo\n")
    print("| Grupo | Paquetes propios | Instalado (MiB) | Comprimido estimado (MiB) |")
    print("|---|---:|---:|---:|")
    filas = []
    for g, lista in grupos_raiz.items():
        otras = set()
        for h, l2 in grupos_raiz.items():
            if h != g:
                otras.update(l2)
        propios = todos - alcanzables(otras & raices)
        filas.append((tam(propios), g, len(propios)))
    for t, g, n in sorted(filas, reverse=True):
        print(f"| {g} | {n} | {t / MIB:,.0f} | {t * proporcion / MIB:,.0f} |")
    compartido = total_instalado - sum(f[0] for f in filas)
    print(f"| Compartido entre grupos | | {compartido / MIB:,.0f} | "
          f"{compartido * proporcion / MIB:,.0f} |")

    # Quién trae cada paquete grande: los que dependen de él directamente
    # y los pedidos de la lista (o de void-mklive) que lo arrastran.
    inversas = {}
    for p, ds in deps.items():
        for d in ds:
            inversas.setdefault(d, set()).add(p)
    cierres = {r: alcanzables([r]) for r in raices}

    def corta(nombres, n=3):
        nombres = sorted(nombres)
        if len(nombres) <= n:
            return ", ".join(nombres) or "—"
        return ", ".join(nombres[:n]) + f" (+{len(nombres) - n})"

    print("\n### Los 25 paquetes más grandes\n")
    print("| Paquete | Instalado (MiB) | Depende de él | Lo traen (pedidos) |")
    print("|---|---:|---|---|")
    for n in sorted(todos, key=lambda p: -int(paquetes[p].get("installed_size", 0)))[:25]:
        traen = [r for r, c in cierres.items() if n in c and r != n]
        if n in raices:
            traen.append("(pedido)")
        print(f"| {paquetes[n]['pkgver']} | {int(paquetes[n].get('installed_size', 0)) / MIB:,.1f} "
              f"| {corta(inversas.get(n, ()))} | {corta(traen)} |")

    firmware = leer(os.path.join(a.informe, "du-firmware.txt"), "")
    if firmware:
        print("\n### Firmware por carpeta (MiB sin comprimir, las 20 más grandes)\n")
        print("| Carpeta | MiB |")
        print("|---|---:|")
        for linea in firmware.splitlines()[:20]:
            mb, carpeta = linea.split(None, 1)
            print(f"| {carpeta} | {mb} |")

    def tamano(nombre):
        v = leer(os.path.join(a.informe, f"tamano-initrd-{nombre}.txt"))
        return int(v) if v and v.isdigit() else None

    t_iso = tamano("iso")
    if t_iso:
        print("\n### Initrd de la live\n")
        print(f"- Como lo hace void-mklive (`dracut -N`, sin hostonly): **{t_iso / MIB:,.0f} MiB**.")
        for nombre, texto in (("sin-red", "Sin los módulos de red (la live no arranca por red)"),
                              ("sin-red-ni-nouveau", "Sin red y sin nouveau")):
            t_otro = tamano(nombre)
            if t_otro:
                print(f"- {texto}: {t_otro / MIB:,.0f} MiB (ahorra {(t_iso - t_otro) / MIB:,.0f} MiB).")
            else:
                print(f"- {texto}: no se pudo medir.")
        sumas = carpetas_initrd(os.path.join(a.informe, "initrd-iso-lista.txt"))
        if sumas:
            print("\n| Dentro del initrd de la ISO (sin comprimir) | MiB |")
            print("|---|---:|")
            for clave, b in sorted(sumas.items(), key=lambda kv: -kv[1])[:15]:
                print(f"| {clave} | {b / MIB:,.1f} |")

    faltan = sorted(p for p in pedidos if p not in paquetes)
    if faltan:
        print(f"\nPedidos que no quedaron instalados: {', '.join(faltan)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
