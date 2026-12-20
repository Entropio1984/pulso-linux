#!/bin/bash
# Libera espacio en el disco del runner de GitHub (unos 25 GB): la ISO y
# los chroot de xbps-src no caben en los ~14 GB libres de fábrica.
set -u
df -h /
sudo rm -rf /usr/share/dotnet /usr/local/lib/android /opt/ghc \
	/usr/local/.ghcup /opt/hostedtoolcache/CodeQL /usr/local/share/boost \
	/usr/share/swift /usr/local/julia* 2>/dev/null
sudo docker image prune -af >/dev/null 2>&1 || true
df -h /
