# Informe de la fase 0, segunda parte: pasa / no pasa

> **Borrador.** Faltan los resultados de los arranques con LUKS (marcados
> `TODO-LUKS`): después de la clave el arranque todavía se traba.

- **Fecha:** 20-12-2026.
- **Evidencia:** corrida
  [50611517974](https://github.com/Entropio1984/pulso-linux/actions/runs/50611517974)
  de la CI (commit `08f0761`): trabajos de instalación (ext4 y LUKS),
  `xbps` y `machine-id` de dos instalaciones. Para comparar los cierres de
  Plymouth también cuenta la corrida
  [50609986277](https://github.com/Entropio1984/pulso-linux/actions/runs/50609986277)
  (commit `52802ae`), con la misma prueba de arranques. Cada trabajo deja
  su resumen en la pestaña *Summary*; las capturas van también en el
  registro.
- **Alcance:** instalar con Calamares desde la raíz de la ISO de prueba
  de la primera parte en un disco de 16 GiB, con ext4 y con ext4 + LUKS,
  y arrancar ese disco en QEMU con UEFI y con BIOS: cuatro arranques por
  firmware, con los dos kernels y las dos formas de cerrar Plymouth. Cómo
  está armada la prueba: [LEEME](../../pruebas/fase0/instalacion/LEEME.md).
  La primera parte está en el [informe anterior](informe.md).

## Resultado

| # | Prueba | Resultado | En una línea |
|---|---|---|---|
| F0-2 | Calamares con la secuencia 1.1 | ✅ pasa | Instala de punta a punta en unos 4 min sin `localecfg` y con `machineid` sin systemd, y se cierra solo; hicieron falta seis ajustes de configuración (sección 1) |
| F0-3 | `machine-id` | ✅ pasa | Dos instalaciones dan identificadores distintos, de 32 caracteres hexadecimales, y el sistema arrancado conserva el suyo |
| F0-4 | `resolv.conf` | ✅ pasa | Queda igual tras éxito, error, cancelación y `SIGKILL`, sea enlace, archivo o no exista; con `SIGKILL` lo devuelve el intento siguiente |
| F0-5 | Progreso | ✅ pasa | 100 avisos en 182 s, nunca más de 3 s sin aviso, 17 textos distintos, con la compilación DKMS incluida |
| F0-6 | Ganchos en el `chroot` | ✅ pasa | `50-grub` no crea `grub.cfg` antes de `bootloader`; `10-dkms` no recompila lo ya compilado |
| F0-7 | Candado | ✅ pasa | El descriptor no cruza `pkexec` 127; un hijo que lo hereda no se traba; otro proceso espera |
| F0-11 | GRUB | ✅ pasa | `saved_entry` con forma `submenú>entrada`; `grub-reboot` vale una sola vez y la vuelta atrás funciona, con BIOS y UEFI, en ext4 y en ext4 + LUKS |
| F0-12 | Particionado manual | ✅ pasa | El particionado manual de Calamares no se puede limitar a ext4; `--post-copia` reconoce lo instalado y rechaza Btrfs, LVM y `/boot` cifrada o en FAT32 |
| F0-16 | Plymouth | ✅ pasa, con un aviso | Carga desde el initramfs, pide la clave de LUKS (con ñ y @, teclado `la-latin1`) y, cerrado al final de la etapa 1, deja ver LightDM sin la consola; con el kernel 6.12 pinta el fondo a medias |

![De Plymouth a LightDM con el cierre al final de la etapa 1, y el pedido de la clave de LUKS](capturas-instalacion.jpg)

## 1. Calamares 3.4.3 en Void (F0-2, F0-5)

La secuencia de las notas (1.1) funciona como está: sin `localecfg`, con
`machineid` sin systemd y con `pulsoextras` llamando a la `--post-copia`.
Todo lo que hizo falta está en la configuración de Calamares o en
`pulso-calamares`, y queda anotado en el código de la prueba:

- **`locale`:** Void no tiene `/etc/locale.gen`. Sin
  `localeGenPath: /etc/default/libc-locales`, el módulo cae en `locale -a`.
- **`keyboard`:** con `guessLayout: true` (el de fábrica), `es_CO` elige
  la distribución de España; ningún español de Latinoamérica da `latam`.
  Pulso usa `guessLayout: false` y la live arranca con `latam`. Calamares
  traduce `latam` a la consola como `la-latin1`, que es la que dracut mete
  en el initramfs (sección 2).
- **`machineid`:** `entropy-files: []`. Void usa `seedrng` y
  `/var/lib/urandom` no existe: con el valor de fábrica el módulo falla.
  El `machine-id` lo hace la `--post-copia` (notas 1.2).
- **Pantallas:** un módulo con pantalla la agrega aunque esté solo en
  `exec`, y lo que hace al entrar y al salir (zona horaria, idioma y
  usuario en Global Storage) solo pasa si se muestra. `locale`,
  `keyboard` y `users` van en `show`.
- **Final:** `quit-at-end` solo cierra Calamares si la secuencia termina
  en una pantalla; con `exec` al final queda abierto y sin nada que
  mostrar. Pulso termina en la pantalla `finished`, cuyo
  `restartNowCommand` de fábrica es `systemctl`: hay que cambiarlo por
  `reboot`.
- **Texto de la barra:** con pybind11 no cambia ("TODO: update
  prettyname" en el código). `pulso-calamares` lo arregla (`revision=2`).
- **Grupos:** `bluetooth` con `must_exist: false` funciona: Calamares lo
  crea como grupo del sistema y el usuario queda en él (notas 1.1).

Queda una cosa para la fase 1: en la primera pantalla los botones de
abajo salen en inglés ("Back", "Next", "Cancel") y el resto en español;
se traducen recién al pasar de pantalla. Es un parche chico en
`pulso-calamares`.

**Progreso (F0-5).** El prototipo de `pulsoextras` convierte las líneas
`PULSO-PROGRESO` de la `--post-copia` en la barra: 100 avisos en 182 s,
17 textos distintos y nunca más de 3 s sin aviso, también mientras DKMS
compila el módulo de prueba (44 s por kernel).

Tiempos de la instalación con ext4: 4 min 11 s de Calamares, de los que
la `--post-copia` se lleva unos 3 min (44 s de `xbps-reconfigure -fa`,
88 s de DKMS para los dos kernels, 6 s de initramfs por kernel). Con
LUKS: TODO-LUKS.

## 2. LUKS: lo que no se ve sin arrancar (F0-11, F0-16)

**dracut dentro del `chroot` no pone `rd.luks.uuid`.** dracut-ng solo
enciende `hostonly_cmdline` fuera de un `chroot`, así que el initramfs
que se arma durante la instalación no lleva el UUID del disco cifrado. Y
el módulo `crypt` de dracut sin systemd solo prepara el pedido de la
clave si la línea del kernel trae `rd.luks.uuid`, `rd.luks.partuuid`,
`rd.luks.serial` o `rd.auto=1`. Sin eso no pide la clave, no encuentra la
raíz y a los 5 minutos cae en la consola de emergencia. Así quedó la
corrida
[50607633451](https://github.com/Entropio1984/pulso-linux/actions/runs/50607633451).

El módulo `grubcfg` de Calamares lo resuelve poniendo `rd.luks.uuid` en
`GRUB_CMDLINE_LINUX` cuando hay dracut. Pulso no usa `grubcfg` (el
instalador de texto tiene que hacer lo mismo), así que lo hace la
`--post-copia`: un `rd.luks.uuid=` por cada línea de `/etc/crypttab`. La
prueba lo comprueba desde afuera en `grub.cfg`. Un initramfs rehecho
después en el sistema instalado (`xbps-reconfigure`) ya lleva el UUID
adentro, pero la línea de GRUB no estorba.

**La clave con el teclado latinoamericano.** La clave de la prueba es
`pulso-ñ@2026`, escrita con las posiciones de las teclas del teclado
latinoamericano. TODO-LUKS. dracut mete `la-latin1` en el initramfs
leyendo `KEYMAP` de `/etc/rc.conf` (la configuración de dracut de Void
trae `i18n_vars`); no hace falta `vconsole.conf`.

**Solo en la CI:** dentro del contenedor, `cryptsetup open` se colgaba
esperando a udev, porque `/run/udev` es el del runner. La prueba usa
`DM_DISABLE_UDEV=1`. En la live no pasa.

## 3. Plymouth (F0-16)

**Carga y pedido de la clave.** dracut mete el tema (7 archivos) y
`script.so` en el initramfs de los dos kernels, que pesa unos 22 MiB con
los controladores de video de QEMU. Plymouth aparece unos 4,5 s después
del encendido, contando el firmware y GRUB. Con LUKS, TODO-LUKS.

**Cierre.** Se probaron las dos formas de las notas (2.5), cada una con
los dos kernels y los dos firmwares, y se miró cuadro por cuadro qué hay
en pantalla entre el último cuadro de Plymouth y LightDM:

| Cierre | Arranques | Con la consola de texto a la vista | Negro entre Plymouth y LightDM |
|---|---:|---:|---:|
| Al final de la etapa 1 de runit (`plymouth quit --retain-splash`) | TODO-LUKS | 0 | ~1,2 a 1,4 s |
| Lo cierra LightDM | TODO-LUKS | TODO-LUKS | ~0,6 a 0,7 s |

Con el cierre de LightDM, en BIOS y con el kernel 6.12 se ve
`pulso-prueba login:` (la consola de `agetty`) unos 0,3 s antes de
LightDM, en las dos corridas. Al final de la etapa 1, `agetty` todavía no
escribió nada cuando Plymouth se va, y la pantalla queda negra hasta que
LightDM pinta. **Pulso cierra Plymouth al final de la etapa 1**, con un
archivo en `/etc/runit/core-services/` como el de la prueba. El segundo
de negro se mira en la fase 1, con el tema definitivo y en una máquina
real.

**El aviso: fondo a medias con el kernel 6.12.** Con `linux-lts` (6.12),
Plymouth pinta su fondo solo detrás de los dibujos y el resto de la
pantalla queda negro, en casi todos los cuadros de cada arranque
(22 de 23 en ext4 en esta corrida). Con 6.18 pasó en un solo cuadro. La
sospecha es el traspaso del framebuffer del firmware (`efifb` o `vesafb`)
al controlador DRM (`bochs` en QEMU): Plymouth empieza sobre el primero y,
cuando llega el segundo, solo repinta lo que cambia. En una máquina real
pasa lo mismo con `amdgpu`, `i915` o `nouveau`, y 6.12 es el kernel de
respaldo y el de las Kepler, así que no se puede dejar así. Para la fase
1, en este orden: que el tema vuelva a pintar todo el fondo cada tanto, y
si no alcanza, empaquetar un Plymouth más nuevo en el repositorio de
Pulso (las notas 2.5 ya lo preveían).

## 4. GRUB, kernels y ganchos (F0-6, F0-11)

- **En el `chroot` (F0-6):** `xbps-reconfigure -fa` no dejó `grub.cfg`
  (no existe `/boot/grub` todavía, como dijo la live en la primera
  parte), y `xbps-reconfigure -f` de cada kernel no recompiló el módulo
  DKMS ya compilado.
- **`saved_entry`:** queda con la forma `submenú>entrada` del kernel
  principal (6.18), dentro de "opciones avanzadas".
- **`grub-reboot`:** el kernel de respaldo arranca una sola vez, GRUB
  borra `next_entry` al usarlo y el arranque siguiente vuelve solo al
  principal. Igual con BIOS y con UEFI, en ext4 y en ext4 + LUKS.
- **Una actualización de kernel en el sistema instalado:** el agente
  corre `xbps-reconfigure -f` de los dos kernels; rehace los dos
  initramfs en 16 s y, después de que `50-grub` regenera el menú,
  `saved_entry` sigue apuntando a una entrada que existe.
- El mismo disco arranca con los dos firmwares: GRUB de UEFI en la
  partición EFI (con el respaldo `EFI/BOOT/BOOTX64.EFI`) y GRUB de BIOS
  en el MBR, con una partición BIOS boot en la GPT.

## 5. `resolv.conf`, candado y esquemas (F0-4, F0-7, F0-12)

- **F0-4:** 12 casos (enlace, archivo o ausente; éxito, error,
  cancelación o `SIGKILL`). Siempre queda igual. Con `SIGKILL` el `trap`
  no corre y la copia queda puesta, y la devuelve el intento siguiente,
  como preveían las notas (1.3). En la instalación de verdad, el
  `resolv.conf` del destino quedó igual que en la imagen de la live.
- **F0-7:** con `pkexec` 127 el descriptor 9 no cruza: el candado lo toma
  el motor que ya corre como root. Un hijo que hereda el 9 no se traba; un
  hijo que abre el archivo de nuevo y llama a `flock` sí (por eso se mira
  el 9 antes); otro proceso espera y se rinde a los 2 s.
- **F0-12:** el particionado manual de Calamares ofrece todo sistema de
  archivos que `kpmcore` sepa crear (`availableFileSystemTypes` solo vale
  para "borrar el disco"), y `lvm.enable: false` solo esconde los
  botones para crear grupos nuevos. No se puede limitar a ext4, así que
  decide la `--post-copia` (notas 2.4): `esquema()` mira la raíz y `/boot`
  (`findmnt`) y lo que las sostiene (`lsblk -s`). Acepta ext4 y ext4 +
  LUKS con `/boot` ext4 aparte; rechaza, con el motivo, la raíz cifrada
  sin `/boot` aparte, `/boot` cifrada o en FAT32, Btrfs, LVM y LUKS
  sobre LVM. En las dos instalaciones reconoció el esquema. La ventana
  que avisa y apaga el arranque de prueba es de la fase 1 (#52).

## 6. Lo que se aprendió de la CI

- Los artefactos siguen sin poder bajarse desde el entorno de Claude: las
  capturas de Calamares, de Plymouth y de LightDM van en el registro.
- Calamares en una pantalla virtual: Xvfb sin `-noreset` se reinicia al
  irse el último cliente y pierde la distribución de teclado. En el
  registro de Calamares, la presentación anota "Next slide" cada segundo:
  para ver si se colgó hay que mirar las otras líneas.
- En BIOS, QEMU a veces manda dos eventos `RESET` en el mismo reinicio,
  a unos 60 ms; la prueba los cuenta como uno.
- Tiempos: la instalación, unos 5 min con ext4 y TODO-LUKS con LUKS; los
  ocho arranques, 3,5 min con ext4 y TODO-LUKS con LUKS.

## 7. Cambios que salen de aquí

| Dónde | Cambio |
|---|---|
| Plan, 2.3 (`--post-copia`) | `rd.luks.uuid=` de cada línea de `/etc/crypttab` en `GRUB_CMDLINE_LINUX` |
| Plan, sección 11, y notas 2.5 | Plymouth se cierra al final de la etapa 1 de runit (`plymouth quit --retain-splash`), no desde LightDM |
| Plan, fase 1 (tema `pulso`) | Fondo a medias con 6.12: el tema repinta todo el fondo; si no alcanza, Plymouth más nuevo en el repositorio de Pulso |
| Notas 1.1 | `localeGenPath`, `guessLayout: false`, `entropy-files: []` y `restartNowCommand` sin `systemctl` |
| Fase 1, `pulso-calamares` | Parche para los botones en inglés de la primera pantalla |

## Pendiente de la fase 0

- **Julián:** F0-14, la GT 740 real con la ISO de prueba y el
  `nvidia470` de Pulso.
