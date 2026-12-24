# ISO de prueba de la GT 740 (F0-14)

No es la ISO de Pulso: no trae instalador. Sirve para ver en el equipo
real si `linux-lts` (6.12) con el `nvidia470` de Pulso da video, y para
sacar el registro de nouveau, que deja la pantalla en negro.

## Por qué existe

El 20-12-2026 se arrancó la ISO de la fase 0 (kernel 6.18) en el equipo de
la GT 740 (GK107, EVGA, BIOS, monitor por HDMI):

| Arranque | Resultado |
|---|---|
| Normal (nouveau) | pantalla en negro; no se llega a ninguna tty |
| `nomodeset` | consola; void-mklive apaga LightDM a propósito |
| `modprobe.blacklist=nouveau` | consola; LightDM corre pero nunca arranca Xorg |

El tercer caso tiene causa conocida: sin controlador de video, en BIOS no
hay `/dev/dri` ni `/dev/fb0`, elogind no marca `seat0` como gráfico y
LightDM (`logind-check-graphical=true` de fábrica) espera para siempre.
`50-pulso-sin-kms.conf` lo cambia. El modo seguro de Pulso va a necesitar
lo mismo. La causa de la pantalla en negro con nouveau no se sabe todavía.

## Entradas del menú (BIOS)

1. **NVIDIA 470**: `nvidia-drm` cargado al arrancar (`modeset=0`, como
   Void), `ibt=off`.
2. **Video básico (VESA)**: sin NVIDIA ni nouveau.
3. **Diagnóstico de nouveau**: guarda el estado, carga nouveau, guarda
   otra vez y apaga el equipo a los 2 o 3 minutos.
4. **Solo consola**.

En UEFI queda el menú de void-mklive, que arranca siempre con NVIDIA.

## La memoria PULSO-DIAG

`pulso-diag` busca una memoria USB con esa etiqueta (FAT32) y deja una
carpeta por arranque con `dmesg`, el registro de Xorg, el de LightDM,
`nvidia-smi`, `xrandr` y `glxinfo`. No monta ningún otro disco. Funciona
en los cuatro modos; sin la memoria no guarda nada.

## Construirla

La hace el trabajo `iso-gt740` de la CI con los paquetes del trabajo
`nvidia470`. Para repetir solo eso con los paquetes de otra corrida:
`workflow_dispatch` con `reusar=<corrida>` y `trabajo=iso-gt740`.
`pruebas/fase0/f0-14-qemu.py` arranca las entradas 1 a 3 en QEMU, que no
tiene una NVIDIA: comprueba el menú, el escritorio y la memoria, no el
controlador.
