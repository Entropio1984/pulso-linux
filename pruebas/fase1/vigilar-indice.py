#!/usr/bin/env python3
"""Pide el índice público una y otra vez, como lo harían muchos equipos a la
vez, y anota cuánto tiempo no estuvo. No lo baja: con la redirección alcanza
para saber si el archivo existe y cuál es.

Uso: vigilar-indice.py DIRECCIÓN SALIDA.json   (termina con SIGTERM)
"""
import json
import signal
import sys
import time
import urllib.error
import urllib.request


class SinSeguir(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a):
        return None


def main():
    url, salida = sys.argv[1:3]
    abrir = urllib.request.build_opener(SinSeguir).open
    seguir = [True]
    signal.signal(signal.SIGTERM, lambda *a: seguir.clear())
    pedidos, faltas, otros, hueco, inicio_hueco, direcciones = 0, 0, {}, 0.0, None, []
    while seguir:
        antes = time.monotonic()
        codigo, lugar = None, ""
        try:
            with abrir(url, timeout=10) as r:
                codigo = r.status
        except urllib.error.HTTPError as e:
            codigo, lugar = e.code, e.headers.get("Location", "").split("?")[0]
        except OSError as e:
            codigo = type(e).__name__
        ahora = time.monotonic()
        pedidos += 1
        if codigo == 404:
            faltas += 1
            # Desde el pedido anterior al primer 404: el hueco no pudo ser
            # más largo que esto.
            inicio_hueco = inicio_hueco or antes
        elif codigo in (200, 302):
            if inicio_hueco:
                hueco = max(hueco, ahora - inicio_hueco)
                inicio_hueco = None
            if lugar and (not direcciones or direcciones[-1] != lugar):
                direcciones.append(lugar)
        else:
            otros[str(codigo)] = otros.get(str(codigo), 0) + 1
        time.sleep(0.2)
    if inicio_hueco:
        hueco = max(hueco, time.monotonic() - inicio_hueco)
    with open(salida, "w", encoding="utf-8") as f:
        json.dump({"pedidos": pedidos, "faltas": faltas, "hueco": round(hueco, 2), "otros": otros,
                   "cambios": max(0, len(direcciones) - 1), "terminó_sin_indice": inicio_hueco is not None}, f,
                  ensure_ascii=False)
        f.write("\n")
    print(f"{pedidos} pedidos del índice, {faltas} sin él; hueco más largo: {hueco:.2f} s"
          + (f"; otras respuestas: {otros}" if otros else ""))


if __name__ == "__main__":
    main()
