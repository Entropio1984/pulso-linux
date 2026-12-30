#!/usr/bin/env python3
"""Corre una orden con la cuenta y el entorno de la sesión de XFCE abierta.

Uso (como root): en-sesion.py CUENTA ORDEN [ARGUMENTO ...]
"""
import os
import pwd
import subprocess
import sys

cuenta = pwd.getpwnam(sys.argv[1])
pid = subprocess.run(["pgrep", "-n", "-x", "-u", cuenta.pw_name, "xfce4-session"],
                     capture_output=True, text=True, check=False).stdout.strip()
if not pid:
    sys.exit("no hay una sesión de XFCE abierta")
with open(f"/proc/{pid}/environ", encoding="utf-8", errors="surrogateescape") as f:
    entorno = dict(v.split("=", 1) for v in f.read().split("\0") if "=" in v)
os.initgroups(cuenta.pw_name, cuenta.pw_gid)
os.setgid(cuenta.pw_gid)
os.setuid(cuenta.pw_uid)
os.chdir(cuenta.pw_dir)
os.execvpe(sys.argv[2], sys.argv[2:], entorno)
