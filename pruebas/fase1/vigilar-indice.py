#!/usr/bin/env python3
"""Pide el índice público una y otra vez, como lo harían muchos equipos a la
vez, y anota cuánto tiempo no estuvo y cuándo empezó a verse el nuevo. No lo
baja: con la redirección alcanza para saber si existe y cuál es.

Uso: vigilar-indice.py DIRECCIÓN SALIDA.json   (termina con SIGTERM)
"""
import http.client
import json
import signal
import sys
import time
import urllib.parse


def pedir(u):
    """(código, archivo al que manda, servidor que contestó)"""
    tipo = http.client.HTTPSConnection if u.scheme == "https" else http.client.HTTPConnection
    c = tipo(u.hostname, u.port, timeout=10)
    try:
        c.connect()
        servidor = c.sock.getpeername()[0]
        c.request("GET", u.path, headers={"User-Agent": "xbps"})
        r = c.getresponse()
        return r.status, r.headers.get("Location", "").split("?")[0].rsplit("/", 1)[-1], servidor
    finally:
        c.close()


def main():
    u, salida = urllib.parse.urlsplit(sys.argv[1]), sys.argv[2]
    seguir = [True]
    signal.signal(signal.SIGTERM, lambda *a: seguir.clear())
    inicio = time.monotonic()
    pedidos, faltas, otros, hueco, inicio_hueco = 0, 0, {}, 0.0, None
    vistos = []      # [segundo, archivo, servidor], cada vez que cambia
    ultima_vez = {}  # archivo: segundo en que se vio por última vez
    while seguir:
        antes = time.monotonic()
        try:
            codigo, archivo, servidor = pedir(u)
        except (OSError, http.client.HTTPException) as e:
            codigo, archivo, servidor = type(e).__name__, "", ""
        ahora = time.monotonic()
        pedidos += 1
        if codigo == 404:
            faltas += 1
            archivo = "404"
            # Desde el pedido anterior al primer 404: el hueco no pudo ser
            # más largo que esto.
            inicio_hueco = inicio_hueco or antes
        elif codigo == 302:
            if inicio_hueco:
                hueco = max(hueco, ahora - inicio_hueco)
                inicio_hueco = None
        else:
            otros[str(codigo)] = otros.get(str(codigo), 0) + 1
        if archivo:
            segundo = round(ahora - inicio, 1)
            if not vistos or vistos[-1][1] != archivo:
                vistos.append([segundo, archivo, servidor])
            ultima_vez[archivo] = segundo
        time.sleep(0.2)
    if inicio_hueco:
        hueco = max(hueco, time.monotonic() - inicio_hueco)
    with open(salida, "w", encoding="utf-8") as f:
        json.dump({"pedidos": pedidos, "faltas": faltas, "hueco": round(hueco, 2), "otros": otros,
                   "vistos": vistos, "terminó_sin_indice": inicio_hueco is not None}, f, ensure_ascii=False)
        f.write("\n")
    texto = f"{pedidos} pedidos del índice, {faltas} sin él; hueco más largo: {hueco:.2f} s"
    indices = [v for v in vistos if v[1] != "404"]
    if len({v[1] for v in indices}) > 1:
        # Con varios servidores atrasados distinto, por un rato se ven los dos.
        nuevo = indices[-1][1]
        desde = next(v[0] for v in indices if v[1] == nuevo)
        mezcla = max(0.0, max(t for a, t in ultima_vez.items() if a not in (nuevo, "404")) - desde)
        texto += f"; el nuevo se vio por primera vez a los {desde:.0f} s, y los dos a la vez durante {mezcla:.0f} s"
    print(texto + (f"; otras respuestas: {otros}" if otros else ""))


if __name__ == "__main__":
    main()
