#!/bin/bash
# En el runner de GitHub: instala QEMU y lo que mira las capturas, y deja
# usar KVM. Va después de armar lo que se prueba: salida/ la crea el
# contenedor de Void (root) y QEMU corre como el usuario del runner.
#
# Uso: ci/instalar-qemu.sh [paquete ...]
set -euo pipefail
sudo apt-get update -q
sudo apt-get install -y -q --no-install-recommends \
	qemu-system-x86 ovmf imagemagick python3-pil python3-numpy "$@"
echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' |
	sudo tee /etc/udev/rules.d/99-kvm4all.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --name-match=kvm
ls -l /dev/kvm || true
sudo chown -R "$(id -u):$(id -g)" salida
