#!/usr/bin/env python3
"""Pasa la clave pública de Pulso al formato en que xbps guarda las claves
que ya aceptó: /var/db/xbps/keys/<huella>.plist. Con ese archivo puesto de
antemano, xbps no pregunta nada (con una línea vacía aceptaría cualquier
clave: ver docs/notas-fase-1.md, sección 2).

La huella es la de xbps: el MD5 de la clave en el formato ssh-rsa.

Uso: clave-plist.py CLAVE_PUBLICA.pem CARPETA [FIRMANTE]
Escribe CARPETA/<huella>.plist y muestra la huella y los bits.
"""
import base64
import hashlib
import os
import struct
import subprocess
import sys

FIRMANTE = "Pulso Linux"  # el mismo que pone repo/indice.sh en el índice


def leer_der(datos, i):
    """Un elemento DER en la posición i: (contenido, posición siguiente)."""
    largo = datos[i + 1]
    i += 2
    if largo & 0x80:
        n = largo & 0x7F
        largo = int.from_bytes(datos[i:i + n], "big")
        i += n
    return datos[i:i + largo], i + largo


def huella_y_bits(pem_ruta):
    # RSAPublicKey ::= SEQUENCE { modulus INTEGER, publicExponent INTEGER }
    der = subprocess.run(
        ["openssl", "rsa", "-pubin", "-in", pem_ruta, "-RSAPublicKey_out", "-outform", "DER"],
        check=True, capture_output=True).stdout
    cuerpo, _ = leer_der(der, 0)
    modulo, i = leer_der(cuerpo, 0)
    exponente, _ = leer_der(cuerpo, i)
    ssh = b"".join(struct.pack(">I", len(x)) + x for x in (b"ssh-rsa", exponente, modulo))
    md5 = hashlib.md5(ssh).hexdigest()
    return ":".join(md5[j:j + 2] for j in range(0, 32, 2)), int.from_bytes(modulo, "big").bit_length()


def main():
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    pem_ruta, carpeta = sys.argv[1:3]
    firmante = sys.argv[3] if len(sys.argv) == 4 else FIRMANTE
    huella, bits = huella_y_bits(pem_ruta)
    with open(pem_ruta, "rb") as f:
        pem = base64.b64encode(f.read()).decode()
    os.makedirs(carpeta, exist_ok=True)
    with open(os.path.join(carpeta, huella + ".plist"), "w", encoding="utf-8") as f:
        f.write(f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple Computer//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>public-key</key>
\t<data>{pem}</data>
\t<key>public-key-size</key>
\t<integer>{bits}</integer>
\t<key>signature-by</key>
\t<string>{firmante}</string>
</dict>
</plist>
""")
    print(huella, bits)


if __name__ == "__main__":
    main()
