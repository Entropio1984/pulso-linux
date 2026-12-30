#!/usr/bin/env python3
"""Qué plantillas de srcpkgs/ se compilan y cuáles ya están publicadas.

El repositorio publicado lleva un archivo, publicado.json, que dice de qué
plantilla salió cada paquete, con la huella de sus archivos:

    {"nvidia470": {"version": "470.256.02_101", "huella": "...",
                   "archivos": {"nonfree/nvidia470-...xbps": "sha256"}}}

Con eso se sabe, sin mirar la historia de git, si una plantilla cambió sin
subir su "revision": una versión publicada no se toca, porque a los equipos
que ya la tienen el cambio no les llegaría nunca.

Uso:
  plan.py matriz [--publicado X] [--todo]
      Para GITHUB_OUTPUT: matriz=[{"paquete":..., "version":...,
      "huella":..., "clave":..., "antes":..., "publicado": true|false}, ...].
      Falla si una plantilla publicada cambió sin subir su versión. --todo:
      compilar todas. "clave" es la de la caché de GitHub: cambia con la
      plantilla, con void-packages y con cada semana. "antes" son las otras
      plantillas de Pulso que necesita, en orden: xbps-src pide que sus
      dependencias ya estén compiladas.
  plan.py nuevas [--publicado X] [PLANTILLA ...]
      Nombres de las que falta publicar (de esas, o de todas).
  plan.py anotar PLANTILLA CARPETA
      Escribe CARPETA/plantilla.json con los .xbps que hay en ella. Los de
      "antes" se borran, porque cada uno se publica desde su propio trabajo.
      Falla si queda alguno que no es de esa plantilla.
  plan.py juntar CARPETA [--publicado X]
      Prepara lo que se firma. CARPETA/nuevos/ tiene una carpeta por
      plantilla, con su plantilla.json; se revisa que los paquetes sean los
      mismos y se agregan publicado.json (el de antes más lo nuevo), el
      índice publicado, si ya hay uno, desde.txt (la suma de ese índice) y
      resumen.md para quien aprueba.
  plan.py bajar PLANTILLA CARPETA --publicado X --desde DIRECCIÓN
      Baja de la Release sus paquetes ya publicados y revisa que sean los
      mismos.

--publicado: el publicado.json que dejó "publicar.py estado", con el índice
al lado. Si no está, todavía no se publicó nada. No se lee de la dirección
pública, porque va unos minutos atrasada.
"""
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import time
import urllib.request

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRCPKGS = os.path.join(RAIZ, "srcpkgs")


def leer(ruta):
    """El contenido, o None si no está."""
    if not ruta or not os.path.exists(ruta):
        return None
    with open(ruta, "rb") as f:
        return f.read()


def leer_publicado(ruta):
    if "://" in ruta:
        sys.exit("--publicado es el archivo que deja \"publicar.py estado\", no una dirección")
    datos = leer(ruta)
    return json.loads(datos) if datos else {}


def bajar(direccion):
    for intento in range(1, 6):
        try:
            with urllib.request.urlopen(direccion, timeout=300) as r:
                return r.read()
        except OSError as e:
            print(f"No se pudo bajar {direccion}: {e} (intento {intento} de 5)", file=sys.stderr)
        time.sleep(intento * 3)
    sys.exit(f"No se pudo bajar {direccion}")


def plantillas():
    """Las carpetas con plantilla. Los subpaquetes son enlaces y no cuentan."""
    for n in sorted(os.listdir(SRCPKGS)):
        d = os.path.join(SRCPKGS, n)
        if not os.path.islink(d) and os.path.isfile(os.path.join(d, "template")):
            yield n


def nombres(paquete):
    """Los paquetes que salen de esa plantilla: ella y sus subpaquetes."""
    return {paquete} | {n for n in os.listdir(SRCPKGS)
                        if os.path.islink(os.path.join(SRCPKGS, n))
                        and os.readlink(os.path.join(SRCPKGS, n)).rstrip("/") == paquete}


def leer_plantilla(paquete, expresion):
    """Una expresión de bash con las variables de la plantilla, que se lee
    como la lee xbps-src."""
    return subprocess.run(
        ["bash", "-c", f'. "$1" >/dev/null 2>&1; echo "{expresion}"', "-", os.path.join(SRCPKGS, paquete, "template")],
        capture_output=True, text=True, check=False).stdout.strip()


def version(paquete):
    r = leer_plantilla(paquete, "${version}_${revision}")
    if not re.fullmatch(r"[^-_\s]+_[0-9]+", r):
        sys.exit(f"srcpkgs/{paquete}: no se pudo leer la versión ({r!r})")
    return r


def necesita(paquete):
    """Las otras plantillas de Pulso que necesita, en el orden en que se
    compilan."""
    plantilla_de = {n: p for p in plantillas() for n in nombres(p)}
    orden = []

    def visitar(p, camino):
        for d in leer_plantilla(p, "$hostmakedepends $makedepends $depends").split():
            d = plantilla_de.get(re.split("[<>=]", d)[0])
            if d in camino and d != p:
                sys.exit(f"Dependencia circular: {' '.join(camino)} {d}")
            if d and d != p and d not in orden:
                visitar(d, camino + [d])
                orden.append(d)

    visitar(paquete, [paquete])
    return orden


def huella(paquete):
    """Cambia si cambia cualquier archivo de la plantilla (o su permiso)."""
    r = subprocess.run(["git", "ls-files", "-s", "--", f"srcpkgs/{paquete}"], cwd=RAIZ,
                       capture_output=True, check=True).stdout
    if not r:
        sys.exit(f"srcpkgs/{paquete}: no está en git")
    return hashlib.sha256(r).hexdigest()


def clave(huella_plantilla):
    """Lo que ya se compiló sirve mientras no cambie la plantilla ni con qué
    se compila. Dura una semana como mucho: las bibliotecas de Void cambian
    todos los días, y conviene enterarse de que algo dejó de compilar."""
    with open(os.path.join(RAIZ, "config.env"), encoding="utf-8") as f:
        fijada = re.search(r"^VOID_PACKAGES_REV=(\S+)", f.read(), re.M)[1]
    receta = b""
    for guion in "xbps-src.sh", "void-al-dia.sh":
        with open(os.path.join(RAIZ, "ci", guion), "rb") as f:
            receta += f.read()
    rev = os.environ.get("PULSO_VOID_PACKAGES_REV") or fijada
    semana = time.strftime("%G-%V", time.gmtime())
    return hashlib.sha256("|".join([huella_plantilla, rev, semana]).encode() + receta).hexdigest()[:20]


def plan(publicado):
    filas, cambiadas = [], []
    for p in plantillas():
        v, h = version(p), huella(p)
        antes = publicado.get(p, {})
        ya = antes.get("version") == v
        if ya and antes.get("huella") != h:
            cambiadas.append(f"srcpkgs/{p} cambió, pero su versión sigue siendo {v}, que ya está "
                             "publicada. Sube \"revision\": si no, el cambio no llega a nadie.")
        filas.append({"paquete": p, "version": v, "huella": h, "clave": clave(h), "antes": " ".join(necesita(p)),
                      "publicado": ya})
    if cambiadas:
        for c in cambiadas:
            print(f"::error title=Versión repetida::{c}")
            print(c, file=sys.stderr)
        sys.exit(1)
    return filas


def sha256(ruta):
    h = hashlib.sha256()
    with open(ruta, "rb") as f:
        for bloque in iter(lambda: f.read(1 << 20), b""):
            h.update(bloque)
    return h.hexdigest()


def paquetes_en(carpeta):
    for base, _, archivos in os.walk(carpeta):
        for a in archivos:
            if a.endswith(".xbps"):
                yield os.path.relpath(os.path.join(base, a), carpeta)


def juntar(carpeta, publicado):
    todo = leer_publicado(publicado)
    indice = leer(os.path.join(os.path.dirname(publicado), "x86_64-repodata")) if publicado else None
    if bool(todo) != bool(indice):
        # Con un índice armado solo con lo nuevo, lo demás desaparecería.
        sys.exit(f"Al lado de {publicado} falta el índice, o al revés: corre \"publicar.py revisar\"")
    filas = []
    nuevos = os.path.join(carpeta, "nuevos")
    for n in sorted(os.listdir(nuevos)):
        with open(os.path.join(nuevos, n, "plantilla.json"), encoding="utf-8") as f:
            d = json.load(f)
        if set(d["archivos"]) != set(paquetes_en(os.path.join(nuevos, n))):
            sys.exit(f"{n}: sobran o faltan paquetes")
        for r, suma in d["archivos"].items():
            if sha256(os.path.join(nuevos, n, r)) != suma:
                sys.exit(f"{r} no es el que se compiló y se probó")
        nombre = d.pop("paquete")
        peso = sum(os.path.getsize(os.path.join(nuevos, n, r)) for r in d["archivos"])
        filas.append(f"| {nombre} | {todo.get(nombre, {}).get('version', 'ninguna')} | {d['version']} "
                     f"| {len(d['archivos'])} ({peso / 1048576:.1f} MiB) |")
        todo[nombre] = d
    if not filas:
        sys.exit(f"No hay paquetes en {nuevos}")
    with open(os.path.join(carpeta, "publicado.json"), "w", encoding="utf-8") as f:
        json.dump(todo, f, indent=1, sort_keys=True)
    if indice:
        with open(os.path.join(carpeta, "x86_64-repodata"), "wb") as f:
            f.write(indice)
    # publicar.py no cambia el índice si el que está puesto ya no es este.
    with open(os.path.join(carpeta, "desde.txt"), "w", encoding="utf-8") as f:
        f.write((hashlib.sha256(indice).hexdigest() if indice else "ninguno") + "\n")
    with open(os.path.join(carpeta, "resumen.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(["| Plantilla | Publicada hoy | Nueva | Paquetes |", "|---|---|---|---|", *filas, ""]))
    print("\n".join(filas))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("orden", choices=["matriz", "nuevas", "anotar", "juntar", "bajar"])
    p.add_argument("resto", nargs="*")
    p.add_argument("--publicado", default="")
    p.add_argument("--desde", default="")
    p.add_argument("--todo", action="store_true")
    a = p.parse_args()

    if a.orden == "matriz":
        filas = plan({} if a.todo else leer_publicado(a.publicado))
        for f in filas:
            print(f"{f['paquete']} {f['version']}: {'ya publicado' if f['publicado'] else 'se compila'}",
                  file=sys.stderr)
        print("matriz=" + json.dumps(filas))

    elif a.orden == "nuevas":
        filas = plan(leer_publicado(a.publicado))
        desconocidas = set(a.resto) - {f["paquete"] for f in filas}
        if desconocidas:
            sys.exit("No hay plantilla para: " + " ".join(sorted(desconocidas)))
        print("\n".join(f["paquete"] for f in filas
                        if not f["publicado"] and (not a.resto or f["paquete"] in a.resto)))

    elif a.orden == "anotar":
        paquete, carpeta = a.resto
        de_antes = {f"{n}-{version(p)}" for p in necesita(paquete) for n in nombres(p)}
        for r in list(paquetes_en(carpeta)):
            if os.path.basename(r).rsplit(".", 2)[0] in de_antes:
                os.remove(os.path.join(carpeta, r))
        archivos = {r: sha256(os.path.join(carpeta, r)) for r in sorted(paquetes_en(carpeta))}
        v = version(paquete)
        suyos = {f"{n}-{v}" for n in nombres(paquete)}
        hay = {os.path.basename(r).rsplit(".", 2)[0] for r in archivos}
        if f"{paquete}-{v}" not in hay:
            sys.exit(f"En {carpeta} no está {paquete}-{v}")
        if hay - suyos:
            sys.exit("No son de esta plantilla: " + " ".join(sorted(hay - suyos)) + ". xbps-src compiló una "
                     "dependencia desde la fuente, y ci/void-al-dia.sh tendría que evitarlo.")
        with open(os.path.join(carpeta, "plantilla.json"), "w", encoding="utf-8") as f:
            json.dump({"paquete": paquete, "version": v, "huella": huella(paquete), "archivos": archivos},
                      f, indent=1, sort_keys=True)
        print(f"{paquete} {v}: {len(archivos)} paquetes")

    elif a.orden == "juntar":
        juntar(a.resto[0], a.publicado)

    elif a.orden == "bajar":
        paquete, carpeta = a.resto
        d = leer_publicado(a.publicado).get(paquete)
        if not d:
            sys.exit(f"{paquete} no está en {a.publicado}")
        for r, suma in d["archivos"].items():
            destino = os.path.join(carpeta, r)
            os.makedirs(os.path.dirname(destino), exist_ok=True)
            datos = bajar(f"{a.desde}/{os.path.basename(r)}")
            if hashlib.sha256(datos).hexdigest() != suma:
                sys.exit(f"{os.path.basename(r)}: el de {a.desde} no es el que se publicó")
            with open(destino, "wb") as f:
                f.write(datos)
            print(f"bajado: {r}")


if __name__ == "__main__":
    main()
