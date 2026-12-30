#!/usr/bin/env python3
"""Publica una carpeta de paquetes firmados en una Release de GitHub, que es
el repositorio de xbps de los equipos con Pulso.

Una Release no permite reemplazar un archivo: hay que borrar el viejo y
subir el nuevo. Con el índice eso dejaría a todos los equipos sin
repositorio mientras dura la subida, o hasta la próxima publicación si la
subida falla. Por eso el índice se cambia así:

    1. se suben los paquetes nuevos con sus firmas (nadie los ve todavía);
    2. el índice nuevo se sube como x86_64-repodata.nuevo;
    3. se borra el .anterior de la publicación pasada (GitHub no acepta
       dos archivos con el mismo nombre);
    4. x86_64-repodata pasa a llamarse x86_64-repodata.anterior;
    5. x86_64-repodata.nuevo pasa a llamarse x86_64-repodata.

Entre 4 y 5 no hay ninguna subida, y si 5 falla se deshace 4. Si el
proceso muere justo ahí, lo arregla "revisar", que el flujo corre siempre
al final (y también la siguiente publicación, al empezar).

La dirección pública va atrasada: GitHub guarda cada respuesta unos
minutos, también los 404, y no todos los pedidos llegan al mismo servidor.
Para los equipos no es un problema (ven el índice anterior, y sus paquetes
siguen ahí), pero aquí obliga a dos cosas: lo publicado se lee siempre por
la API ("estado"), y después de cada cambio se espera hasta que se vea.

Uso (con GITHUB_TOKEN y GITHUB_REPOSITORY, como en GitHub Actions):
  publicar.py estado RELEASE CARPETA   baja lo publicado: el índice y
                                 publicado.json (ninguno, si no hay nada)
  publicar.py publicar RELEASE CARPETA
  publicar.py volver RELEASE     deshace la última publicación
  publicar.py revisar RELEASE    si falta el índice, pone el anterior
  publicar.py vaciar RELEASE     solo para las de prueba (repo-pruebas*)

CARPETA de "publicar": los .xbps nuevos con sus .sig2, x86_64-repodata,
publicado.json y desde.txt, que dice de qué índice publicado salió el nuevo.
"""
import hashlib
import json
import os
import re
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

INDICE = "x86_64-repodata"
MANIFIESTO = "publicado.json"
BASE = "desde.txt"
VERSIONES = 3  # las que se guardan de cada paquete
PAQUETE = re.compile(r"^(?P<nombre>.+)-(?P<version>[^-]+_[0-9]+)\.(?P<arq>x86_64|noarch)\.xbps$")
NOTAS = """Repositorio de paquetes de Pulso Linux, para xbps. Los equipos con Pulso lo usan solos: \
no hace falta bajar nada de aquí a mano.

Cada paquete va firmado con la clave de Pulso (`repo/pulso.pub.pem`). Los archivos los pone y los quita \
el flujo "Publicar paquetes"; lo que se cambie a mano se pierde o deja a los equipos sin repositorio."""
NOTAS_PRUEBAS = """Pruebas automáticas de la publicación de paquetes. **No sirve para instalar nada:** \
se vacía en cada prueba y está firmado con claves de un solo uso."""


class Error(Exception):
    pass


def sha256(ruta):
    h = hashlib.sha256()
    with open(ruta, "rb") as f:
        for bloque in iter(lambda: f.read(1 << 20), b""):
            h.update(bloque)
    return h.hexdigest()


class Release:
    """Una Release y sus archivos, por la API REST de GitHub."""

    def __init__(self, etiqueta):
        self.etiqueta = etiqueta
        self.repo = os.environ["GITHUB_REPOSITORY"]
        self.token = os.environ["GITHUB_TOKEN"]
        self.api = os.environ.get("GITHUB_API_URL", "https://api.github.com") + "/repos/" + self.repo
        servidor = os.environ.get("GITHUB_SERVER_URL", "https://github.com")
        self.publica = f"{servidor}/{self.repo}/releases/download/{etiqueta}"
        self.espera = float(os.environ.get("PULSO_ESPERA", "3"))
        # Cuánto se espera a que la dirección pública muestre un cambio.
        self.paciencia = float(os.environ.get("PULSO_PACIENCIA", "900"))
        self.datos = None

    # --- pedidos ---------------------------------------------------------

    def pedir(self, metodo, url, cuerpo=None, archivo=None, intentos=5, tal_vez=()):
        """Un pedido a la API. Reintenta lo que puede ser pasajero (sin red,
        5xx, límite de pedidos). tal_vez: códigos que no son una falla."""
        for intento in range(1, intentos + 1):
            cabeceras = {"Authorization": f"Bearer {self.token}", "Accept": "application/vnd.github+json",
                         "X-GitHub-Api-Version": "2022-11-28", "User-Agent": "publicar.py"}
            datos = None
            try:
                if archivo:
                    datos = open(archivo, "rb")
                    cabeceras["Content-Type"] = "application/octet-stream"
                    cabeceras["Content-Length"] = str(os.path.getsize(archivo))
                elif cuerpo is not None:
                    datos = json.dumps(cuerpo).encode()
                    cabeceras["Content-Type"] = "application/json"
                pedido = urllib.request.Request(url, data=datos, method=metodo, headers=cabeceras)
                with urllib.request.urlopen(pedido, timeout=900 if archivo else 60) as r:
                    texto = r.read()
                    return json.loads(texto) if texto else {}
            except urllib.error.HTTPError as e:
                detalle = e.read()[:300].decode(errors="replace")
                if e.code in tal_vez:
                    return None
                motivo = f"HTTP {e.code} {detalle}"
                if e.code < 500 and e.code not in (403, 408, 429):
                    raise Error(f"{metodo} {url}: {motivo}") from None
            except OSError as e:
                motivo = f"sin respuesta ({e})"
            finally:
                if archivo and datos:
                    datos.close()
            print(f"{metodo} {url.split('?')[0]}: {motivo} (intento {intento} de {intentos})", file=sys.stderr)
            if intento < intentos:
                time.sleep(self.espera * intento)
        raise Error(f"{metodo} {url}: {motivo}")

    # --- la Release y sus archivos ---------------------------------------

    def buscar(self):
        self.datos = self.pedir("GET", f"{self.api}/releases/tags/{self.etiqueta}", tal_vez=(404,))
        return self.datos is not None

    def crear(self):
        prueba = self.etiqueta.startswith("repo-pruebas")
        self.datos = self.pedir("POST", f"{self.api}/releases", {
            "tag_name": self.etiqueta,
            # Las pruebas corren en PR, con un commit que no es de ninguna rama.
            "target_commitish": "main" if prueba else os.environ.get("GITHUB_SHA", "main"),
            "name": "Pruebas del repositorio" if prueba else f"Repositorio de paquetes ({self.etiqueta})",
            "body": NOTAS_PRUEBAS if prueba else NOTAS,
            # Nunca como "la última versión": ese lugar es de la ISO.
            "prerelease": prueba, "make_latest": "false"})
        print(f"Release nueva: {self.etiqueta}")

    def archivos(self, limpiar=True):
        """Nombre: datos. Borra lo que quedó de una subida cortada (GitHub lo
        deja vacío, en estado "starter", y con el nombre ocupado)."""
        todos, pagina = {}, 1
        while True:
            parte = self.pedir("GET", f"{self.api}/releases/{self.datos['id']}/assets?per_page=100&page={pagina}")
            for a in parte:
                if a["state"] == "uploaded":
                    todos[a["name"]] = a
                elif limpiar:
                    self.borrar(a)
            if len(parte) < 100:
                return todos
            pagina += 1

    def borrar(self, archivo):
        self.pedir("DELETE", f"{self.api}/releases/assets/{archivo['id']}", tal_vez=(404,))

    def subir(self, ruta, nombre):
        """Sube y revisa. Si la respuesta se pierde, el archivo puede haber
        quedado entero, a medias o no estar: se mira antes de repetir."""
        suma, url = sha256(ruta), self.datos["upload_url"].split("{")[0]
        for intento in range(1, 6):
            try:
                self.pedir("POST", f"{url}?name={urllib.parse.quote(nombre)}", archivo=ruta, intentos=1)
            except Error as e:
                print(e, file=sys.stderr)
            a = self.archivos().get(nombre)
            if a and self.es_igual(a, suma, ruta):
                return a
            if a:
                self.borrar(a)
            if intento < 5:
                time.sleep(self.espera * intento)
        raise Error(f"No se pudo subir {nombre}")

    @staticmethod
    def es_igual(archivo, suma, ruta):
        if archivo.get("digest"):
            return archivo["digest"] == "sha256:" + suma
        return archivo["size"] == os.path.getsize(ruta)

    def renombrar(self, archivo, nombre):
        """Con el nombre ya puesto no falla: una respuesta perdida no se
        confunde con un cambio que no se hizo."""
        url = f"{self.api}/releases/assets/{archivo['id']}"
        for intento in range(1, 6):
            try:
                a = self.pedir("PATCH", url, {"name": nombre}, intentos=1)
            except Error as e:
                print(e, file=sys.stderr)
                try:
                    a = self.pedir("GET", url, intentos=1)
                except Error:
                    a = {}
            if a.get("name") == nombre:
                return
            if intento < 5:
                time.sleep(self.espera * intento)
        raise Error(f"No se pudo renombrar {archivo['name']} a {nombre}")

    def bajar(self, archivo):
        """El contenido, por la API."""
        for intento in range(1, 6):
            pedido = urllib.request.Request(f"{self.api}/releases/assets/{archivo['id']}", headers={
                "Accept": "application/octet-stream", "User-Agent": "publicar.py"})
            # Solo para la API: el servidor de los archivos, a donde manda
            # después, rechaza un pedido que la traiga.
            pedido.add_unredirected_header("Authorization", f"Bearer {self.token}")
            try:
                with urllib.request.urlopen(pedido, timeout=300) as r:
                    datos = r.read()
                if self.suma(archivo) in (None, hashlib.sha256(datos).hexdigest()):
                    return datos
                motivo = "llegó cambiado"
            except OSError as e:
                motivo = str(e)
            print(f"{archivo['name']}: {motivo} (intento {intento} de 5)", file=sys.stderr)
            time.sleep(self.espera * intento)
        raise Error(f"No se pudo bajar {archivo['name']}: {motivo}")

    @staticmethod
    def suma(archivo):
        """Su sha256 según GitHub, o None si no la da."""
        return (archivo.get("digest") or "").removeprefix("sha256:") or None

    # --- lo que ve un equipo -------------------------------------------------

    def se_ve(self, nombre, suma):
        """Si la dirección pública ya muestra ese contenido."""
        pedido = urllib.request.Request(f"{self.publica}/{nombre}", headers={"User-Agent": "publicar.py"})
        try:
            with urllib.request.urlopen(pedido, timeout=60) as r:
                return hashlib.sha256(r.read()).hexdigest() == suma
        except OSError:
            return False

    def se_baja(self, nombre, largo):
        """Lo mismo para un paquete, sin bajarlo entero: pide un byte y mira
        de cuántos es."""
        pedido = urllib.request.Request(f"{self.publica}/{nombre}", headers={
            "User-Agent": "publicar.py", "Range": "bytes=0-0"})
        try:
            with urllib.request.urlopen(pedido, timeout=60) as r:
                return r.headers.get("Content-Range", "").endswith(f"/{largo}")
        except OSError:
            return False

    def esperar(self, listo):
        """Los segundos que tardó en cumplirse, o None si se acabó la
        paciencia."""
        inicio = time.monotonic()
        while not listo():
            if time.monotonic() - inicio > self.paciencia:
                return None
            time.sleep(self.espera)
        return time.monotonic() - inicio

    def esperar_indice(self, suma):
        segundos = self.esperar(lambda: self.se_ve(INDICE, suma))
        if segundos is not None:
            print(f"La dirección pública ya muestra el índice (tardó {segundos:.0f} s)")
        return segundos is not None

    # --- cambiar un archivo sin dejar el hueco -----------------------------

    def cambiar(self, ruta, nombre, queda=".anterior"):
        """Pone "ruta" con ese nombre; el que estaba queda con esa
        terminación. Devuelve False si ya era el mismo."""
        suma, todos = sha256(ruta), self.archivos()
        viejo = todos.get(nombre)
        if viejo and self.es_igual(viejo, suma, ruta):
            return False
        for sobra in (nombre + ".nuevo", nombre + ".retirado"):
            if sobra in todos:
                self.borrar(todos.pop(sobra))
        nuevo = self.subir(ruta, nombre + ".nuevo")
        if viejo:
            if nombre + queda in todos:
                self.borrar(todos[nombre + queda])
            self.renombrar(viejo, nombre + queda)
        try:
            self.renombrar(nuevo, nombre)
        except Error:
            if viejo:
                self.renombrar(viejo, nombre)
                print(f"{nombre}: quedó el anterior", file=sys.stderr)
            raise
        return True

    def reponer(self, nombre):
        """Si el archivo no está y el anterior sí, lo vuelve a poner."""
        todos = self.archivos()
        if nombre in todos or nombre + ".anterior" not in todos:
            return False
        self.renombrar(todos[nombre + ".anterior"], nombre)
        print(f"{nombre} no estaba: se puso el anterior")
        return True


def publicar(r, carpeta):
    nuevos = sorted(n for n in os.listdir(carpeta) if n.endswith((".xbps", ".sig2")))
    for n in (INDICE, MANIFIESTO, BASE):
        if not os.path.isfile(os.path.join(carpeta, n)):
            raise Error(f"Falta {n} en {carpeta}")
    for n in nuevos:
        if n.endswith(".xbps") and (not PAQUETE.match(n) or n + ".sig2" not in nuevos):
            raise Error(f"{n}: no tiene nombre de paquete, o le falta la firma")
        # GitHub cambia en silencio los nombres con otros caracteres, y xbps
        # no encontraría el paquete.
        if not re.fullmatch(r"[A-Za-z0-9._+-]+", n):
            raise Error(f"{n}: ese nombre no sirve en una Release")

    if not r.buscar():
        r.crear()
    revisar(r)

    # Antes de tocar nada: lo publicado no cambia.
    todos = r.archivos()
    distintos = [n for n in nuevos if n in todos
                 and not r.es_igual(todos[n], sha256(os.path.join(carpeta, n)), os.path.join(carpeta, n))]
    if distintos:
        raise Error("Ya están publicados con otro contenido (sube \"revision\"): " + " ".join(distintos))
    # El índice nuevo es el publicado más lo nuevo. Si salió de otro (se
    # publicó algo mientras esperaba la aprobación, o se leyó mal), ponerlo
    # les quitaría paquetes a los equipos.
    suma = sha256(os.path.join(carpeta, INDICE))
    with open(os.path.join(carpeta, BASE), encoding="utf-8") as f:
        base = f.read().strip()
    hoy = todos.get(INDICE)
    hoy = (r.suma(hoy) or hashlib.sha256(r.bajar(hoy)).hexdigest()) if hoy else "ninguno"
    if hoy not in (base, suma):
        raise Error("El índice publicado no es el que se usó para armar este: hay que empezar de nuevo")

    for n in nuevos:
        if n not in todos:
            r.subir(os.path.join(carpeta, n), n)
            print(f"subido: {n}")
    # En cuanto un equipo ve el índice nuevo, pide los paquetes.
    for n in nuevos:
        if r.esperar(lambda n=n: r.se_baja(n, os.path.getsize(os.path.join(carpeta, n)))) is None:
            raise Error(f"{n} está subido, pero no se puede bajar: el índice no se tocó")
    for n in (INDICE, MANIFIESTO):
        print(f"{n}: {'cambiado' if r.cambiar(os.path.join(carpeta, n), n) else 'era el mismo'}")

    if not r.esperar_indice(suma):
        volver(r, esperar=False)
        raise Error("La dirección pública no muestra el índice nuevo: se volvió al anterior")
    limpiar(r, carpeta)
    print(f"Publicado en {r.publica}")


def limpiar(r, carpeta):
    """Deja las últimas versiones de cada paquete. Las que nombra el
    manifiesto quedan siempre: son las que usan los equipos."""
    with open(os.path.join(carpeta, MANIFIESTO), encoding="utf-8") as f:
        en_uso = {os.path.basename(a) for d in json.load(f).values() for a in d["archivos"]}
    grupos = {}
    todos = r.archivos()
    for n, a in todos.items():
        m = PAQUETE.match(n)
        if m:
            grupos.setdefault((m["nombre"], m["arq"]), []).append((a["created_at"], a["id"], n))
    for lista in grupos.values():
        for _, _, n in sorted(lista, reverse=True)[VERSIONES:]:
            if n not in en_uso:
                r.borrar(todos[n])
                if n + ".sig2" in todos:
                    r.borrar(todos[n + ".sig2"])
                print(f"borrado por viejo: {n}")


def revisar(r):
    return any([r.reponer(n) for n in (INDICE, MANIFIESTO)])


def estado(r, carpeta):
    """Lo publicado, para armar lo siguiente. Solo lee."""
    os.makedirs(carpeta, exist_ok=True)
    todos = r.archivos(limpiar=False) if r.buscar() else {}
    hay = [n for n in (INDICE, MANIFIESTO) if n in todos]
    if len(hay) == 1:
        raise Error(f"En {r.etiqueta} está {hay[0]} pero falta el otro: corre \"publicar.py revisar {r.etiqueta}\"")
    for n in (INDICE, MANIFIESTO):
        ruta = os.path.join(carpeta, n)
        if n in hay:
            with open(ruta, "wb") as f:
                f.write(r.bajar(todos[n]))
        elif os.path.exists(ruta):
            os.remove(ruta)
    print(f"{r.etiqueta}: {'lo publicado quedó en ' + carpeta if hay else 'todavía no se publicó nada'}")


def volver(r, esperar=True):
    """Pone otra vez el índice y el manifiesto anteriores; los que estaban
    quedan como .retirado hasta la próxima publicación.

    Se suben de nuevo, para que tengan la fecha de hoy. xbps le dice al
    servidor de cuándo es el índice que ya tiene, y si el que hay es más
    viejo no lo baja: los equipos que alcanzaron a ver la publicación que se
    retira se quedarían con ella. Con xbps 0.60.7 y GitHub no pasa, solo
    porque xbps no repite la fecha después de una redirección; en un espejo
    sin redirección sí pasa."""
    todos = r.archivos()
    if INDICE + ".anterior" not in todos:
        raise Error("No hay una publicación anterior a la que volver")
    with tempfile.TemporaryDirectory() as d:
        for n in (INDICE, MANIFIESTO):
            if n + ".anterior" not in todos:
                continue
            ruta = os.path.join(d, n)
            with open(ruta, "wb") as f:
                f.write(r.bajar(todos[n + ".anterior"]))
            print(f"{n}: {'volvió el anterior' if r.cambiar(ruta, n, queda='.retirado') else 'ya era el anterior'}")
        if esperar and not r.esperar_indice(sha256(os.path.join(d, INDICE))):
            raise Error("El índice anterior está puesto, pero la dirección pública todavía no lo muestra")


def vaciar(r):
    if not r.etiqueta.startswith("repo-pruebas"):
        raise Error("Solo se vacía una Release de pruebas (repo-pruebas...)")
    todos = r.archivos()
    for a in todos.values():
        r.borrar(a)
    print(f"{r.etiqueta}: {len(todos)} archivos borrados")


def main():
    ordenes = {"estado": 4, "publicar": 4, "volver": 3, "revisar": 3, "vaciar": 3}
    if len(sys.argv) < 2 or ordenes.get(sys.argv[1]) != len(sys.argv):
        sys.exit(__doc__)
    # Cada línea sale en el momento: el registro de GitHub les pone la hora.
    sys.stdout.reconfigure(line_buffering=True)
    orden, r = sys.argv[1], Release(sys.argv[2])
    try:
        if orden == "publicar":
            publicar(r, sys.argv[3])
        elif orden == "estado":
            estado(r, sys.argv[3])
        elif not r.buscar():
            if orden == "volver":
                raise Error(f"No existe la Release {r.etiqueta}")
            print(f"Todavía no existe la Release {r.etiqueta}: nada que hacer")
        else:
            {"volver": volver, "revisar": revisar, "vaciar": vaciar}[orden](r)
    except Error as e:
        print(f"::error title=Publicación::{e}")
        sys.exit(1)


if __name__ == "__main__":
    main()
