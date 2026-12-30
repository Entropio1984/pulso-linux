#!/usr/bin/env python3
"""Un GitHub de mentira, con lo justo de las Releases: la API que usa
repo/publicar.py y la descarga pública que usan los equipos (contesta 302 a
otra dirección, que acepta Range, como la de verdad).

Sirve para lo que en GitHub no se puede provocar: que una llamada falle,
que se pierda la respuesta, que una subida quede a medias o que todo se
corte en un punto exacto de la publicación.

Se usa como módulo (Servidor) o suelto:
  github_simulado.py PUERTO CARPETA   reparte los archivos de la carpeta en
                                      /pulso/pulso/releases/download/repo/
"""
import hashlib
import http.server
import json
import os
import sys
import threading
import time
import urllib.parse


class Servidor:
    def __init__(self, puerto=0):
        self.releases = {}      # etiqueta: {"id": n, "assets": {id: archivo}}
        self.contador = 100
        self.escrituras = 0     # llamadas que cambian algo, desde "armar"
        self.fallas = None      # (primera, última, modo)
        self.caido = False      # nada contesta, ni las lecturas
        self.vistos = []        # índice visible después de cada escritura
        self.candado = threading.RLock()
        servidor = self

        class Manejador(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *a):
                pass

            def do_GET(self):
                servidor.atender(self, "GET")

            def do_POST(self):
                servidor.atender(self, "POST")

            def do_PATCH(self):
                servidor.atender(self, "PATCH")

            def do_DELETE(self):
                servidor.atender(self, "DELETE")

        self.http = http.server.ThreadingHTTPServer(("127.0.0.1", puerto), Manejador)
        self.http.daemon_threads = True
        self.puerto = self.http.server_address[1]
        self.base = f"http://127.0.0.1:{self.puerto}"

    def iniciar(self):
        threading.Thread(target=self.http.serve_forever, daemon=True).start()
        return self

    # --- fallas a pedido ---------------------------------------------------

    def armar(self, primera=0, ultima=0, modo=None):
        """Desde la escritura "primera" hasta "ultima" (contando de 1), falla
        así: "502" no hace nada y da error; "perdida" lo hace, pero la
        respuesta no llega; "a-medias" deja la subida incompleta; "corte"
        deja de contestar para siempre, también las lecturas."""
        with self.candado:
            self.escrituras, self.caido, self.vistos = 0, False, []
            self.fallas = (primera, ultima, modo) if modo else None

    # --- estado ------------------------------------------------------------

    def archivo(self, etiqueta, nombre):
        for a in self.releases.get(etiqueta, {"assets": {}})["assets"].values():
            if a["name"] == nombre and a["state"] == "uploaded":
                return a
        return None

    def contenido(self, etiqueta, nombre):
        a = self.archivo(etiqueta, nombre)
        return a["datos"] if a else None

    def nombres(self, etiqueta):
        return sorted(a["name"] for a in self.releases[etiqueta]["assets"].values())

    def crear_release(self, etiqueta, extra=None):
        self.contador += 1
        self.releases[etiqueta] = {"id": self.contador, "assets": {}, "extra": extra or {}}
        return self.releases[etiqueta]

    def agregar(self, etiqueta, nombre, datos, estado="uploaded"):
        self.contador += 1
        a = {"id": self.contador, "name": nombre, "datos": datos, "state": estado,
             "size": len(datos) if estado == "uploaded" else 0,
             "digest": "sha256:" + hashlib.sha256(datos).hexdigest(),
             "created_at": f"2026-12-30T00:00:00.{self.contador:06d}Z"}
        self.releases[etiqueta]["assets"][a["id"]] = a
        return a

    @staticmethod
    def publico(a):
        return {k: v for k, v in a.items() if k != "datos"}

    def buscar_id(self, numero):
        for r in self.releases.values():
            if numero in r["assets"]:
                return r, r["assets"][numero]
        return None, None

    # --- pedidos -------------------------------------------------------------

    def atender(self, m, metodo):
        u = urllib.parse.urlparse(m.path)
        largo = int(m.headers.get("Content-Length") or 0)
        cuerpo = m.rfile.read(largo) if largo else b""
        with self.candado:
            if self.caido:
                return self.colgar(m)
            falla = None
            if metodo != "GET":
                self.escrituras += 1
                if self.fallas and self.fallas[0] <= self.escrituras <= self.fallas[1]:
                    falla = self.fallas[2]
            if falla == "corte":
                self.caido = True
                return self.colgar(m)
            es_subida = u.path.startswith("/subidas/")
            if falla == "a-medias" and es_subida:
                r = next(r for r in self.releases.values() if r["id"] == int(u.path.split("/")[2]))
                etiqueta = next(e for e, x in self.releases.items() if x is r)
                self.agregar(etiqueta, urllib.parse.parse_qs(u.query)["name"][0], b"", "starter")
                falla = "502"
            if falla in ("502", "a-medias"):
                self.vistos.append(self.indice())
                return self.contestar(m, 502, {"message": "falla provocada"})
            if u.path.startswith("/blob/"):
                return self.blob(m, int(u.path.split("/")[2]))
            codigo, datos = self.api(metodo, u, cuerpo)
            if metodo != "GET":
                self.vistos.append(self.indice())
            if falla == "perdida":
                return self.colgar(m)
        if codigo == 302:
            m.send_response(302)
            m.send_header("Location", datos)
            m.send_header("Content-Length", "0")
            m.end_headers()
            return None
        return self.contestar(m, codigo, datos)

    def indice(self):
        for e in self.releases:
            a = self.archivo(e, "x86_64-repodata")
            if a:
                return a["digest"]
        return None

    @staticmethod
    def colgar(m):
        m.close_connection = True
        try:
            m.connection.shutdown(2)
        except OSError:
            pass

    @staticmethod
    def contestar(m, codigo, datos):
        texto = b"" if datos is None else json.dumps(datos).encode()
        m.send_response(codigo)
        m.send_header("Content-Type", "application/json")
        m.send_header("Content-Length", str(len(texto)))
        m.end_headers()
        m.wfile.write(texto)

    def blob(self, m, numero):
        _, a = self.buscar_id(numero)
        if not a:
            return self.contestar(m, 404, {"message": "Not Found"})
        datos, inicio = a["datos"], 0
        rango = m.headers.get("Range")
        if rango and rango.startswith("bytes="):
            inicio = int(rango[6:].split("-")[0])
            if inicio >= len(datos):
                return self.contestar(m, 416, {"message": "Range"})
            m.send_response(206)
            m.send_header("Content-Range", f"bytes {inicio}-{len(datos) - 1}/{len(datos)}")
        else:
            m.send_response(200)
        m.send_header("Content-Length", str(len(datos) - inicio))
        m.send_header("Last-Modified", m.date_time_string(int(a.get("mtime", time.time()))))
        m.end_headers()
        m.wfile.write(datos[inicio:])
        return None

    def api(self, metodo, u, cuerpo):
        p = [urllib.parse.unquote(x) for x in u.path.strip("/").split("/")]
        q = urllib.parse.parse_qs(u.query)
        no_esta = (404, {"message": "Not Found"})
        # /DUEÑO/REPO/releases/download/ETIQUETA/NOMBRE
        if metodo == "GET" and p[2:4] == ["releases", "download"]:
            a = self.archivo(p[4], p[5]) if p[4] in self.releases else None
            return (302, f"{self.base}/blob/{a['id']}?sig=abc%2Bdef&se=2026") if a else no_esta
        if p[0] == "subidas":  # /subidas/ID?name=
            etiqueta = next((e for e, r in self.releases.items() if r["id"] == int(p[1])), None)
            nombre = q["name"][0]
            if any(a["name"] == nombre for a in self.releases[etiqueta]["assets"].values()):
                return 422, {"message": "Validation Failed", "errors": [{"code": "already_exists"}]}
            return 201, self.publico(self.agregar(etiqueta, nombre, cuerpo))
        if p[0] != "repos" or p[3] != "releases":
            return no_esta
        resto = p[4:]
        if metodo == "POST" and not resto:
            d = json.loads(cuerpo)
            if d["tag_name"] in self.releases:
                return 422, {"message": "already_exists"}
            r = self.crear_release(d["tag_name"], d)
            return 201, self.ver_release(r)
        if metodo == "GET" and resto[0] == "tags":
            r = self.releases.get(resto[1])
            return (200, self.ver_release(r)) if r else no_esta
        if resto[0] == "assets":
            r, a = self.buscar_id(int(resto[1]))
            if not a:
                return no_esta
            if metodo == "DELETE":
                del r["assets"][a["id"]]
                return 204, None
            if metodo == "PATCH":
                nombre = json.loads(cuerpo)["name"]
                if any(x["name"] == nombre and x is not a for x in r["assets"].values()):
                    return 422, {"message": "Validation Failed", "errors": [{"code": "already_exists"}]}
                a["name"] = nombre
            return 200, self.publico(a)
        if metodo == "GET" and resto[1:] == ["assets"]:
            r = next(r for r in self.releases.values() if r["id"] == int(resto[0]))
            n, pagina = int(q["per_page"][0]), int(q["page"][0])
            todos = [self.publico(a) for a in r["assets"].values()]
            return 200, todos[(pagina - 1) * n:pagina * n]
        return no_esta

    def ver_release(self, r):
        return {"id": r["id"], "upload_url": f"{self.base}/subidas/{r['id']}{{?name,label}}"}


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    s = Servidor(int(sys.argv[1]))
    s.crear_release("repo")
    carpeta = sys.argv[2]

    # La carpeta se lee en cada pedido: la prueba cambia los archivos.
    def archivo(etiqueta, nombre):
        ruta = os.path.join(carpeta, os.path.basename(nombre))
        if etiqueta != "repo" or not os.path.isfile(ruta):
            return None
        with open(ruta, "rb") as f:
            datos = f.read()
        s.releases["repo"]["assets"] = {i: a for i, a in s.releases["repo"]["assets"].items()
                                        if a["name"] != nombre}
        a = s.agregar("repo", nombre, datos)
        a["mtime"] = os.stat(ruta).st_mtime
        return a

    s.archivo = archivo
    s.http.serve_forever()


if __name__ == "__main__":
    main()
