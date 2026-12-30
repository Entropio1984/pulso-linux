# ISO de prueba de la GT 740 (F0-14)

No es la ISO de Pulso: no trae instalador. Sirve para ver en el equipo
real si `linux-lts` (6.12) con el `nvidia470` de Pulso da video, y si el
sistema vuelve solo al video básico cuando no. **Las dos cosas pasaron el
29-12-2026.**

## Lo que se sabe del equipo real

GT 740 (GK107, EVGA), BIOS, arranque desde Ventoy, monitor por HDMI.

| Fecha | Arranque | Resultado |
|---|---|---|
| 20-12-2026 | ISO de la fase 0 (6.18), nouveau | negro; no se llega a ninguna tty |
| 20-12-2026 | la misma, `nomodeset` | consola; void-mklive apaga LightDM a propósito |
| 20-12-2026 | la misma, sin nouveau | consola; LightDM corre pero nunca arranca Xorg |
| 29-12-2026 | esta ISO (6.12), NVIDIA, Ventoy normal | negro justo después del `login:` |
| 29-12-2026 | esta ISO, VESA, Ventoy normal | XFCE |
| 29-12-2026 | esta ISO, NVIDIA, Ventoy modo grub2 | XFCE, pero solo a 640x480 |
| 29-12-2026 | esta ISO, NVIDIA con `nvidia-drm.modeset=1` a mano | XFCE a 2560x1440 |
| 29-12-2026 | esta ISO con `nvidia470` `_101`, NVIDIA, sin agregar nada | XFCE a 2560x1440 y 59,95 Hz |
| 29-12-2026 | el mismo arranque, sin confirmar la imagen | a los 2 minutos, XFCE con `vesa` a 1280x1024 |

- **Sin controlador, LightDM no arranca Xorg:** en BIOS no hay
  `/dev/dri` ni `/dev/fb0`, elogind no marca `seat0` como gráfico y
  LightDM (`logind-check-graphical=true` de fábrica) espera para
  siempre. `50-pulso-sin-kms.conf` lo cambia. El modo seguro de Pulso va
  a necesitar lo mismo.
- **NVIDIA no dibujaba:** el parche del 470 para Linux 6.12 exige
  `nvidia-drm.modeset=1` y el paquete no lo traía. nvidia-drm quitaba la
  tarjeta al registrarla y Xorg nunca elegía `nvidia`: sin framebuffer
  fallaba en bucle (negro) y con el de GRUB dibujaba `fbdev` a 640x480.
  Con `nvidia-drm.modeset=1` escrito a mano en el menú, funcionó; desde
  `nvidia470-470.256.02_101` va de fábrica. Detalle en la sección 15 del
  [plan](../../docs/plan-pulso-linux.md).
- **La vuelta sola funciona después de que NVIDIA dibujó:** los módulos
  se descargan y `vesa` toma la tarjeta. Queda a 1280x1024 porque la BIOS
  de la tarjeta no ofrece más (sus modos van de 320x200 a 1280x1024).
- **nouveau:** Lázaro ya sabía que cuelga esta tarjeta. No se prueba más.

## Qué hacer en el equipo

1. Arrancar la entrada **1. NVIDIA 470** (da igual si Ventoy va en modo
   normal o en modo grub2).
2. Tomar una foto de la ventana que se abre con el escritorio.
3. No tocar nada durante 2 minutos: tiene que volver solo al video
   básico y abrir otra ventana. Otra foto, y listo.

Si la pantalla queda en negro, también hay que esperar: a los 2 minutos
aparece el video básico con el motivo.

## El menú

El mismo en isolinux (BIOS) y en GRUB (UEFI, y Ventoy en modo grub2):
`construir.sh` saca las entradas de GRUB de `isolinux.cfg.in` con
`menu-grub.awk`.

1. **NVIDIA 470**.
2. **Ensayo de la vuelta atrás:** Xorg recibe un controlador que no
   existe y falla siempre.
3. **Video básico**, sin NVIDIA: `vesa` a 1280x1024 o, si GRUB o el
   firmware dejaron un framebuffer, `fbdev`.
4. **Solo consola**.

En GRUB el kernel recibe un modo fijo (`gfxpayload`): con `auto`, GRUB
pregunta la resolución por la BIOS de la tarjeta, que por HDMI no
contesta, y queda en 640x480.

## La vuelta atrás (`pulso-video`)

Es el ensayo del vigilante del plan (cambio 38). Vuelve al video básico
si LightDM cae tres veces, si el escritorio no aparece en 90 segundos o
si aparece pero nadie pulsa Enter en 2 minutos: NVIDIA puede estar
dibujando y el monitor no mostrar nada. Para volver detiene LightDM,
quita los módulos de NVIDIA, impide que se carguen otra vez y arranca
LightDM. Lo que dijeron Xorg y el kernel queda en `/var/log/pulso-video`.

`pulso-informe` lo resume en una ventana que cabe en una foto: quién
dibuja, resolución, OpenGL y el motivo si algo falló. Si tampoco hay
video básico, lo escribe en la consola.

No cubre un equipo colgado del todo: ahí solo queda reiniciar y elegir
la entrada 3.

## La memoria PULSO-DIAG (opcional)

`pulso-diag` busca una memoria USB con esa etiqueta (FAT32) y deja una
carpeta por arranque con `dmesg`, los registros de Xorg y de LightDM, el
informe, `nvidia-smi`, `xrandr` y `glxinfo`. No monta ningún otro disco.
Guarda a los 20 segundos y a los 1, 2 y 5 minutos; `pulso-diag ahora`
guarda en el momento. Sin la memoria no guarda nada.

## Construirla y probarla

La hace el trabajo `iso-gt740` de la CI con los paquetes del trabajo
`nvidia470`. Para repetir solo eso con los paquetes de otra corrida:
`workflow_dispatch` con `reusar=<corrida>` y `trabajo=iso-gt740`.

`pruebas/fase0/f0-14-qemu.py` la arranca seis veces en QEMU (isolinux,
UEFI y GRUB como lo carga Ventoy). QEMU no tiene una NVIDIA: comprueba
los menús, el escritorio, la confirmación, la vuelta atrás, el informe y
la memoria, no el controlador.
