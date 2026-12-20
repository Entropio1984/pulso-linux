#!/usr/bin/env python3
"""Particionado de la prueba de instalación (solo CI, fase 0).

Hace lo que haría la pantalla de particionado con "borrar el disco" y
deja en Global Storage lo mismo que el módulo partition (la lista
"partitions", "firmwareType", "efiSystemPartition" y "bootLoader"), para
que mount, fstab y bootloader trabajen igual que en una instalación de
verdad.

Esquemas (los dos de la versión 1, notas 2.4), en GPT para que el mismo
disco arranque con BIOS y con UEFI:
- ext4: BIOS boot (1 MiB), EFI (512 MiB, FAT32), raíz ext4.
- luks: BIOS boot, EFI, /boot ext4 (1 GiB, sin cifrar: GRUB escribe ahí
  grubenv) y raíz ext4 dentro de LUKS2, como lo crea kpmcore.

Se llama "partition" como el módulo de Calamares porque bootloader lo
exige antes que él en la secuencia (module.desc).

Configuración (partition.conf, la escribe instalar.sh): disco,
esquema, clave y respaldo. La clave lleva ñ y @ (se escribe en QEMU con
el teclado latinoamericano); el respaldo, solo letras y números, va en
una segunda ranura de LUKS para que la prueba de arranque pueda seguir
si la primera no entra, y así se ve todo lo demás.
"""
import os
import subprocess
import tempfile
import time

import libcalamares

BIOS = "21686148-6449-6E6F-744E-656564454649"
EFI = "C12A7328-F81F-11D2-BA4B-00A0C93EC93B"
LINUX = "0FC63DAF-8483-4772-8E79-3D69D8477DE4"


def pretty_name():
    return "Preparando el disco de la prueba"


def correr(args, entrada=None):
    libcalamares.utils.debug("partition (prueba): " + " ".join(args))
    r = subprocess.run(args, input=entrada, capture_output=True)
    if r.returncode != 0:
        raise RuntimeError("{} falló ({}): {}".format(
            args[0], r.returncode, r.stderr.decode(errors="replace").strip()))
    return r.stdout.decode(errors="replace")


def esperar(ruta, segundos=30):
    limite = time.time() + segundos
    while not os.path.exists(ruta):
        if time.time() > limite:
            raise RuntimeError("no apareció " + ruta)
        time.sleep(0.2)


def uuid_de(dispositivo):
    return correr(["blkid", "-p", "-s", "UUID", "-o", "value", dispositivo]).strip()


def particion(dispositivo, punto, fs, uuid, **extra):
    p = {
        "device": dispositivo,
        "mountPoint": punto,
        "fs": fs,
        "fsName": extra.pop("fsName", fs),
        "uuid": uuid,
        "claimed": True,
        "partlabel": extra.pop("partlabel", ""),
        "parttype": extra.pop("parttype", ""),
        "partuuid": "",
        "partattrs": 0,
        "features": {},
    }
    p.update(extra)
    return p


def run():
    conf = libcalamares.job.configuration
    disco = conf["disco"]
    esquema = conf.get("esquema", "ext4")
    clave = conf.get("clave", "")
    respaldo = conf.get("respaldo", "")
    libcalamares.job.setprogress(0.05)

    tabla = ["label: gpt",
             "size=1MiB, type={}, name=bios".format(BIOS),
             "size=512MiB, type={}, name=efi".format(EFI)]
    if esquema == "luks":
        tabla.append("size=1GiB, type={}, name=boot".format(LINUX))
    tabla.append("type={}, name=raiz".format(LINUX))
    try:
        correr(["sfdisk", "--wipe", "always", "--wipe-partitions", "always", disco],
               ("\n".join(tabla) + "\n").encode())
        # El disco es un loop con LO_FLAGS_PARTSCAN: el núcleo relee la
        # tabla solo; partx por si acaso.
        subprocess.run(["partx", "-u", disco], capture_output=True)
        n = 4 if esquema == "luks" else 3
        for i in range(1, n + 1):
            esperar("{}p{}".format(disco, i))
        p = lambda i: "{}p{}".format(disco, i)
        libcalamares.job.setprogress(0.2)

        correr(["mkfs.fat", "-F", "32", "-n", "EFI", p(2)])
        lista = [
            particion(p(1), "", "unformatted", "", partlabel="bios", parttype=BIOS),
            particion(p(2), "/boot/efi", "fat32", uuid_de(p(2)), partlabel="efi", parttype=EFI),
        ]
        if esquema == "luks":
            correr(["mkfs.ext4", "-q", "-F", "-L", "boot", p(3)])
            lista.append(particion(p(3), "/boot", "ext4", uuid_de(p(3)), partlabel="boot", parttype=LINUX))
            # Como kpmcore: LUKS2, clave de 512 bits; argon2id por defecto.
            correr(["cryptsetup", "-s", "512", "--batch-mode", "--force-password", "--type", "luks2",
                    "--key-file=-", "luksFormat", p(4)], clave.encode())
            if respaldo:
                with tempfile.TemporaryDirectory(dir="/run") as d:
                    actual = os.path.join(d, "actual")
                    nueva = os.path.join(d, "nueva")
                    for ruta, valor in ((actual, clave), (nueva, respaldo)):
                        with open(os.open(ruta, os.O_WRONLY | os.O_CREAT, 0o600), "wb") as f:
                            f.write(valor.encode())
                    correr(["cryptsetup", "--batch-mode", "--force-password", "--key-file", actual,
                            "luksAddKey", p(4), nueva])
            luks_uuid = correr(["cryptsetup", "luksUUID", p(4)]).strip()
            nombre = "luks-" + luks_uuid
            correr(["cryptsetup", "--key-file=-", "open", p(4), nombre], clave.encode())
            interno = "/dev/mapper/" + nombre
            esperar(interno)
            correr(["mkfs.ext4", "-q", "-F", "-L", "raiz", interno])
            lista.append(particion(p(4), "/", "ext4", uuid_de(interno), fsName="luks2",
                                   partlabel="raiz", parttype=LINUX,
                                   luksMapperName=nombre, luksUuid=luks_uuid,
                                   luksPassphrase=clave))
        else:
            correr(["mkfs.ext4", "-q", "-F", "-L", "raiz", p(3)])
            lista.append(particion(p(3), "/", "ext4", uuid_de(p(3)), partlabel="raiz", parttype=LINUX))
    except RuntimeError as e:
        return ("No se pudo preparar el disco de la prueba", str(e))

    gs = libcalamares.globalstorage
    gs.insert("partitions", lista)
    gs.insert("firmwareType", "efi")
    gs.insert("efiSystemPartition", "/boot/efi")
    gs.insert("bootLoader", {"installPath": disco, "name": disco})
    for q in lista:
        libcalamares.utils.debug("partition (prueba): {device} {fs} {mountPoint} {uuid}".format(**q))
    libcalamares.job.setprogress(1.0)
    return None
