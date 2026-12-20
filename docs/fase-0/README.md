# Fase 0: pruebas de viabilidad

Objetivo y lista completa: [plan](../plan-pulso-linux.md), sección 3, y
[notas de la fase 0](../notas-fase-0.md), sección 4. Esta página dice qué
prueba cada pieza del repositorio y cómo correrla. Los resultados están
en el [informe](informe.md).

## Qué corre en la CI (`.github/workflows/fase0.yml`)

| Prueba | Trabajo de la CI | Script | Qué comprueba |
|---|---|---|---|
| F0-1 | `qemu` (BIOS y UEFI) | `pruebas/fase0/f0-1-qemu.py` | La ISO arranca hasta `login:`, el kernel ve el firmware correcto, los servicios están arriba y LightDM entra solo a XFCE. Capturas del cargador y del escritorio. |
| F0-2, 1.ª parte | `calamares` | `ci/xbps-src.sh pulso-calamares`, `pruebas/fase0/f0-2-calamares.sh` | Calamares 3.4.3 compila con `xbps-src`, se instala en un Void limpio, enlaza sus bibliotecas, arranca sin pantalla y trae los módulos de la secuencia de las notas (1.1). |
| F0-8 | `xbps` | `pruebas/fase0/f0-8-orden-repos.sh` | `00-pulso.conf` gana con los repositorios de Void en `/usr/share/xbps.d` y también copiados a `/etc/xbps.d`; con otro nombre pierde; `bestmatching=true` elige la versión más alta. |
| F0-9 | `nvidia470` | `ci/xbps-src.sh nvidia470`, `pruebas/fase0/f0-9-nvidia470.sh` | El `nvidia470` de Pulso (parches de Lázaro, `revision=100`) se elige en una instalación nueva y reemplaza al de Void, con `-libs-32bit`. DKMS para cada kernel de `NVIDIA470_KERNELS`. |
| F0-10 | `nvidia470` | `pruebas/fase0/xorg-abi.sh` | El Xorg de Void carga `nvidia_drv.so` de la 470 y de la 580 sin error de ABI. |
| F0-13 | `xbps` | `pruebas/fase0/f0-13-noextract.sh` | `noextract` con excepciones de idioma, qué ven `xbps-query` y `xbps-pkgdb`, y que el orden de los archivos importa. |
| F0-15 | `iso` | `iso/construir.sh`, `iso/medir.py` | Tamaño de la ISO candidata a Ligera (XFCE + LXQt) contra 2 GiB, cuánto agrega cada grupo de paquetes, zstd contra xz. |

La ISO de prueba también responde dos preguntas de las notas: si la
SquashFS trae `/boot/grub` (1.4) y qué grupos de `users.conf` existen en
Void (1.1). Quedan en el artefacto `informe-iso`.

## Lo que falta en la fase 0

| Prueba | Qué hace falta |
|---|---|
| F0-2, 2.ª parte; F0-3; F0-4; F0-5; F0-6 | Instalar desde la ISO en QEMU: Calamares con `unpackfs` y un `--post-copia` de prueba. Va en el siguiente PR, con la consola serie que ya usa F0-1. |
| F0-7 | Probar en la live que `pkexec` no deja pasar descriptores. |
| F0-11, F0-12 | `grub-reboot` y vuelta atrás en ext4 y ext4 + LUKS; particionado manual de Calamares. Necesitan la instalación en QEMU. |
| F0-14 | GT 740 real: la prueba la hace Julián con la ISO de prueba y el `nvidia470` de Pulso. |
| F0-16 | Plymouth (rev. 3.3 del plan): tema cargado desde el initramfs, pedido de contraseña de LUKS y cierre antes de LightDM. Necesita la instalación en QEMU con LUKS. |

## Correr una prueba a mano

Con Docker y el repositorio en el directorio actual:

```sh
ci/en-void.sh sh -c 'sh ci/preparar-void.sh bash && bash pruebas/fase0/f0-8-orden-repos.sh'
```

Los resultados quedan en `salida/pruebas/<prueba>/resultado.txt`.
