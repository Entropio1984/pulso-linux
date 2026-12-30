#!/usr/bin/env python3
"""F1-2, primera parte: repo/publicar.py contra un GitHub de mentira.

Repite una publicación cortándola en cada una de sus llamadas, de cuatro
formas distintas, y mira qué índice ve un equipo después. También la repite
con la dirección pública atrasada, como la de verdad. La segunda parte
(f1-2-release.sh) publica en una Release de verdad, donde no se puede
provocar una falla.

Uso: python3 pruebas/fase1/f1-2-simulada.py [--salida DIR]
"""
import argparse
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.dirname(os.path.dirname(AQUI))
sys.dont_write_bytecode = True
sys.path.insert(0, AQUI)
from github_simulado import Servidor  # noqa: E402

INDICE = "x86_64-repodata"
NO_SE_SUBE = "desde.txt"
E = "repo-pruebas"


class Prueba:
    def __init__(self, salida):
        os.makedirs(salida, exist_ok=True)
        self.resultado = open(os.path.join(salida, "resultado.txt"), "w", encoding="utf-8")
        self.registro = open(os.path.join(salida, "registro.txt"), "w", encoding="utf-8")
        self.fallas = 0

    def ver(self, bien, texto):
        linea = f"{'PASA' if bien else 'NO PASA'}: {texto}"
        self.fallas += not bien
        print(linea, flush=True)
        self.resultado.write(linea + "\n")
        self.resultado.flush()

    def correr(self, s, *orden, paciencia=5):
        entorno = dict(os.environ, GITHUB_REPOSITORY="pulso/pulso", GITHUB_TOKEN="prueba",
                       GITHUB_API_URL=s.base, GITHUB_SERVER_URL=s.base, PULSO_ESPERA="0.01",
                       PULSO_PACIENCIA=str(paciencia))
        for v in list(entorno):
            if v.lower() in ("http_proxy", "https_proxy", "all_proxy"):
                del entorno[v]
        r = subprocess.run([sys.executable, os.path.join(RAIZ, "repo", "publicar.py"), *orden],
                           env=entorno, capture_output=True, text=True, check=False)
        self.registro.write(f"$ publicar.py {' '.join(orden)}  (código {r.returncode})\n{r.stdout}{r.stderr}\n")
        self.registro.flush()
        return r.returncode


def carpeta(base, n, paquetes, desde=None):
    """Una publicación: nombre y versión de cada paquete, con contenido
    propio, hecha a partir de otra. El índice y las firmas son de mentira:
    a publicar.py no le importa qué dicen."""
    d = os.path.join(base, f"pub{n}")
    os.makedirs(d, exist_ok=True)
    manifiesto = {}
    for nombre, version in paquetes.items():
        a = f"{nombre}-{version}.x86_64.xbps"
        for sufijo in ("", ".sig2"):
            with open(os.path.join(d, a + sufijo), "w", encoding="utf-8") as f:
                f.write(f"{a}{sufijo} contenido {n}\n" * 50)
        manifiesto[nombre] = {"version": version, "huella": "x", "archivos": {a: "x"}}
    with open(os.path.join(d, INDICE), "w", encoding="utf-8") as f:
        f.write(f"índice {n}: {json.dumps(paquetes, sort_keys=True)}\n")
    with open(os.path.join(d, "publicado.json"), "w", encoding="utf-8") as f:
        json.dump(manifiesto, f)
    with open(os.path.join(d, NO_SE_SUBE), "w", encoding="utf-8") as f:
        f.write((suma(os.path.join(desde, INDICE)) if desde else "ninguno") + "\n")
    return d


def suma(ruta):
    with open(ruta, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


class Equipo:
    """Pide el índice y, si ya tiene uno, dice de cuándo es: el servidor solo
    le manda otro que sea más nuevo. Es más estricto que xbps 0.60.7, que
    después de una redirección no repite la fecha."""
    def __init__(self):
        self.suma = self.fecha = None

    def sincronizar(self, s):
        pedido = urllib.request.Request(f"{s.base}/pulso/pulso/releases/download/{E}/{INDICE}",
                                        headers={"If-Modified-Since": self.fecha} if self.fecha else {})
        abrir = urllib.request.build_opener(urllib.request.ProxyHandler({})).open
        try:
            with abrir(pedido, timeout=10) as r:
                self.suma, self.fecha = hashlib.sha256(r.read()).hexdigest(), r.headers["Last-Modified"]
        except urllib.error.HTTPError as e:
            if e.code not in (304, 404):
                raise
        return self.suma


def ve_un_equipo(s, nombre=INDICE):
    """Lo que baja un equipo desde la dirección pública, o None."""
    abrir = urllib.request.build_opener(urllib.request.ProxyHandler({})).open
    try:
        with abrir(f"{s.base}/pulso/pulso/releases/download/{E}/{nombre}", timeout=10) as r:
            return hashlib.sha256(r.read()).hexdigest()
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise


def completo(s, d):
    """El índice, el manifiesto y los paquetes de esa carpeta están todos."""
    return all(ve_un_equipo(s, n) == suma(os.path.join(d, n)) for n in os.listdir(d) if n != NO_SE_SUBE)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--salida", default=os.path.join(RAIZ, "salida", "pruebas", "f1-2-simulada"))
    t = Prueba(p.parse_args().salida)
    with tempfile.TemporaryDirectory() as base:
        pub = [None]
        for n in range(1, 7):
            pub.append(carpeta(base, n, {"pulso-base": f"{n}_1", "nvidia470": "470_101"}, pub[n - 1]))
        # nvidia470 no cambia entre publicaciones: mismo contenido.
        for d in pub[2:]:
            for a in ("nvidia470-470_101.x86_64.xbps", "nvidia470-470_101.x86_64.xbps.sig2"):
                os.replace(os.path.join(d, a), os.path.join(d, a + ".x"))
                os.remove(os.path.join(d, a + ".x"))
                with open(os.path.join(pub[1], a), "rb") as f, open(os.path.join(d, a), "wb") as g:
                    g.write(f.read())

        # --- varias publicaciones seguidas ----------------------------------
        s = Servidor().iniciar()
        t.ver(t.correr(s, "publicar", E, pub[1]) == 0 and completo(s, pub[1]),
              "la primera publicación crea la Release y se ve entera")
        bien = True
        for n in range(2, 7):
            s.armar()
            bien &= t.correr(s, "publicar", E, pub[n]) == 0 and completo(s, pub[n])
            bien &= ve_un_equipo(s, INDICE + ".anterior") == suma(os.path.join(pub[n - 1], INDICE))
            sin_indice = s.vistos.count(None)
            bien &= sin_indice == 1  # solo entre los dos cambios de nombre
        t.ver(bien, "cinco publicaciones más: cada una deja la anterior como .anterior, y el índice "
                    "solo falta entre los dos cambios de nombre")
        quedan = [n for n in s.nombres(E) if n.startswith("pulso-base-") and n.endswith(".xbps")]
        t.ver(quedan == [f"pulso-base-{n}_1.x86_64.xbps" for n in (4, 5, 6)]
              and "nvidia470-470_101.x86_64.xbps" in s.nombres(E),
              f"quedan las tres últimas versiones de cada paquete ({', '.join(quedan)})")

        # --- una versión publicada no se toca -------------------------------
        antes = {n: s.contenido(E, n) for n in s.nombres(E)}
        otra = carpeta(base, 7, {"pulso-base": "7_1", "nvidia470": "470_101"}, pub[6])
        codigo = t.correr(s, "publicar", E, otra)
        t.ver(codigo == 1 and antes == {n: s.contenido(E, n) for n in s.nombres(E)},
              "un paquete con la misma versión y otro contenido se rechaza sin cambiar nada")
        vieja = carpeta(base, 8, {"pulso-base": "8_1"}, pub[5])
        codigo = t.correr(s, "publicar", E, vieja)
        t.ver(codigo == 1 and antes == {n: s.contenido(E, n) for n in s.nombres(E)},
              "un índice armado con lo que ya no es lo publicado se rechaza sin cambiar nada")

        # --- la dirección pública va atrasada ---------------------------------
        def lee_estado(s, d=os.path.join(base, "estado")):
            codigo = t.correr(s, "estado", E, d)
            hay = {n: suma(os.path.join(d, n)) for n in os.listdir(d)} if os.path.isdir(d) else None
            return codigo, hay

        def igual_a(d):
            return 0, {n: suma(os.path.join(d, n)) for n in (INDICE, "publicado.json")}

        lento = Servidor(guarda=0.6, sitios=3).iniciar()
        bien = lee_estado(lento) == (0, {})
        for _ in range(3):  # alguien pide el índice antes de que exista: queda guardado que no está
            bien &= ve_un_equipo(lento) is None and ve_un_equipo(lento, "publicado.json") is None
        for n in (1, 2, 3):
            bien &= t.correr(lento, "publicar", E, pub[n]) == 0
            bien &= lee_estado(lento) == igual_a(pub[n])
        t.ver(bien, "con la dirección pública atrasada (también con los 404), publica tres veces seguidas y "
                    "\"estado\" lee siempre lo último")
        bien = t.correr(lento, "volver", E) == 0
        visto = {ve_un_equipo(lento) for _ in range(3)}
        t.ver(bien and suma(os.path.join(pub[2], INDICE)) in visto and lee_estado(lento) == igual_a(pub[2]),
              "volver termina cuando ya se ve el índice anterior")
        nunca = Servidor(guarda=3600).iniciar()
        bien = t.correr(nunca, "publicar", E, pub[1]) == 0 and ve_un_equipo(nunca) is not None
        bien &= t.correr(nunca, "publicar", E, pub[2], paciencia=0.3) == 1
        t.ver(bien and lee_estado(nunca) == igual_a(pub[1]),
              "si el índice nuevo no se ve nunca, vuelve el anterior y termina con error")

        # --- volver ----------------------------------------------------------
        equipo = Equipo()
        bien = equipo.sincronizar(s) == suma(os.path.join(pub[6], INDICE))
        bien &= t.correr(s, "volver", E) == 0 and completo(s, pub[5])
        t.ver(bien and equipo.sincronizar(s) == suma(os.path.join(pub[5], INDICE)),
              "volver deja la publicación anterior, y le llega también al equipo que ya tenía la retirada")
        t.ver(t.correr(s, "volver", E) == 0 and completo(s, pub[5]), "volver dos veces no trae de vuelta la retirada")
        t.ver(t.correr(s, "publicar", E, pub[6]) == 0 and completo(s, pub[6])
              and equipo.sincronizar(s) == suma(os.path.join(pub[6], INDICE)), "después de volver se puede publicar")
        s.crear_release("repo")
        s.agregar("repo", INDICE, b"x")
        t.ver(t.correr(s, "vaciar", "repo") == 1 and s.nombres("repo") == [INDICE], "vaciar se niega con la Release real")
        t.ver(t.correr(s, "vaciar", E) == 0 and s.nombres(E) == [], "vaciar limpia la de pruebas")

        # --- cortar en cada llamada ------------------------------------------
        def desde_cero():
            s = Servidor().iniciar()
            assert t.correr(s, "publicar", E, pub[1]) == 0 and t.correr(s, "publicar", E, pub[2]) == 0
            s.armar()
            return s

        s = desde_cero()
        t.correr(s, "publicar", E, pub[3])
        llamadas = s.escrituras
        viejo, nuevo = suma(os.path.join(pub[2], INDICE)), suma(os.path.join(pub[3], INDICE))

        for modo, texto in (("502", "da error una vez"), ("perdida", "se hace, pero la respuesta no llega"),
                            ("a-medias", "deja una subida incompleta")):
            malas = []
            for k in range(1, llamadas + 1):
                s = desde_cero()
                s.armar(k, k, modo)
                if t.correr(s, "publicar", E, pub[3]) != 0 or not completo(s, pub[3]) or \
                        [n for n in s.nombres(E) if n.endswith((".nuevo", ".retirado"))]:
                    malas.append(k)
            t.ver(not malas, f"si una de las {llamadas} llamadas {texto}, reintenta y publica igual"
                             + (f" (falla en {malas})" if malas else ""))

        malas, sin_nada, volvieron = [], 0, 0
        for k in range(1, llamadas + 1):
            # GitHub deja de contestar en la llamada k: el proceso ya no puede
            # hacer nada, ni deshacer. Es lo mismo que si muriera.
            s = desde_cero()
            s.armar(k, k, "corte")
            codigo = t.correr(s, "publicar", E, pub[3])
            s.armar()
            sin_nada += ve_un_equipo(s) is None
            revisar = t.correr(s, "revisar", E)
            despues = ve_un_equipo(s)
            volvieron += despues == viejo
            if codigo != 1 or revisar != 0 or despues not in (viejo, nuevo) or \
                    t.correr(s, "publicar", E, pub[3]) != 0 or not completo(s, pub[3]):
                malas.append(k)
        t.ver(not malas, f"si GitHub deja de contestar en cualquiera de las {llamadas} llamadas, después de "
                         f"\"revisar\" hay un índice bueno y la siguiente publicación termina"
                         + (f" (falla en {malas})" if malas else ""))
        t.ver(sin_nada == 1, f"solo un corte exacto entre los dos cambios de nombre deja sin índice hasta \"revisar\" "
                             f"({sin_nada} de {llamadas}); en {volvieron} siguió el anterior")

        malas = []
        for k in range(1, llamadas + 1):
            # Una falla que dura: el cambio no se puede hacer, pero deshacer sí.
            s = desde_cero()
            s.armar(k, k + 4, "502")
            t.correr(s, "publicar", E, pub[3])
            if ve_un_equipo(s) not in (viejo, nuevo):
                malas.append(k)
        t.ver(not malas, "si una llamada falla cinco veces seguidas, nunca queda sin índice"
                         + (f" (falla en {malas})" if malas else ""))
    print(f"== f1-2-simulada: {t.fallas} fallas")
    sys.exit(1 if t.fallas else 0)


if __name__ == "__main__":
    main()
