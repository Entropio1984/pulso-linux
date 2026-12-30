# Informe de la fase 0, segunda parte: pasa / no pasa

- **Fecha:** 20-12-2026.
- **Evidencia:** corrida
  [50611517974](https://github.com/Entropio1984/pulso-linux/actions/runs/50611517974)
  de la CI (commit `08f0761`): trabajos de instalación (ext4 y LUKS),
  `xbps` y `machine-id` de dos instalaciones. Para comparar los cierres de
  Plymouth también cuenta la corrida
  [50609986277](https://github.com/Entropio1984/pulso-linux/actions/runs/50609986277)
  (commit `52802ae`), con la misma prueba de arranques. LUKS, después de
  sus arreglos: corridas
  [50619505226](https://github.com/Entropio1984/pulso-linux/actions/runs/50619505226)
  (commit `b8121a1`, `/etc/fstab` ordenado) y
  [50622109519](https://github.com/Entropio1984/pulso-linux/actions/runs/50622109519)
  (commit `db5015a`, tema con el isotipo y `elogind`/`polkitd` sin
  servicio de runit), lanzadas a mano solo con la instalación (README,
  "Repetir solo la instalación"). Cada trabajo deja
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
| F0-2 | Calamares con la secuencia 1.1 | ✅ pasa | Instala de punta a punta en 4 a 4,5 min sin `localecfg` y con `machineid` sin systemd, y se cierra solo; hicieron falta seis ajustes de configuración (sección 1) y ordenar `/etc/fstab` para runit (sección 2) |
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
LUKS, 4 min 35 s: lo mismo más formatear y abrir la partición cifrada.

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

**`/etc/fstab` en el orden del disco: runit no arranca.** Con
`rd.luks.uuid`, la clave entraba y el initramfs montaba la raíz, pero el
equipo se quedaba en Plymouth para siempre. Las marcas que la prueba deja
en la consola serie mostraron la etapa 1 de runit esperando en
`/bin/sh -l`: la consola de emergencia, tapada por Plymouth. El módulo
`fstab` de Calamares escribe las particiones en el orden del disco
(`/boot/efi`, `/boot`, `/`), y `03-filesystems.sh` de Void monta con
`mount -a`, que sigue el orden del archivo: con `/boot` aparte,
`/boot/efi` todavía no existe, `mount -a` falla y runit llama a
`emergency_shell`. Con systemd no pasa, porque ordena los montajes por su
cuenta; con ext4 solo tampoco, porque `/boot/efi` está en la raíz. La
`--post-copia` ordena `/etc/fstab` por punto de montaje (como hace el
módulo `mount` de Calamares al montar), y la prueba revisa desde afuera
que cada carpeta vaya después de la que la contiene.

**La clave con el teclado latinoamericano.** La clave de la prueba es
`pulso-ñ@2026`, escrita con las posiciones de las teclas del teclado
latinoamericano. Abrió el disco desde el campo de Plymouth, que mostró un
punto por tecla en los 8 arranques. dracut mete `la-latin1` en el initramfs
leyendo `KEYMAP` de `/etc/rc.conf` (la configuración de dracut de Void
trae `i18n_vars`); no hace falta `vconsole.conf`.

**Solo en la CI:** dentro del contenedor, `cryptsetup open` se colgaba
esperando a udev, porque `/run/udev` es el del runner. La prueba usa
`DM_DISABLE_UDEV=1`. En la live no pasa.

## 3. Plymouth (F0-16)

**Carga y pedido de la clave.** dracut mete el tema y `script.so` en el
initramfs de los dos kernels. Plymouth aparece unos 4,5 s después del
encendido con UEFI y unos 5,5 s con BIOS, contando el firmware y GRUB.
Con LUKS, el campo aparece enseguida, la clave entra y LightDM llega a
los 14 a 16 s del encendido, con el tiempo de escribir la clave.

**El tema de prueba ya es Pulso.** La última corrida usa la vista previa
aprobada, llevada a capas que dibuja `generar.py` desde `isotipo.png`
(los dos están hoy en `srcpkgs/pulso-plymouth/files/`): el isotipo fijo,
la luz que corre por la línea (31 cuadros), el destello con el aura de
los colores del logo y la onda, y el campo de la clave (captura de
arriba). Contra la vista previa, la luz que corre da igual píxel a píxel
(diferencia media 0,02 sobre 255); el destello y la onda, casi igual.
Pesa 1,6 MB, el initramfs pasa de 28,3 MB a 29,0 MB, y `plymouthd` usa
unos 28 MiB en el initramfs. Con Plymouth 24 y el renderizador X11 a
1920x1080, son unos 32 MiB más que el tema con solo la línea, casi todo
por los cuadros de la luz: en la fase 1 hay que bajarlo (menos cuadros,
más chicos, o la luz en partes).

**Cierre.** Se probaron las dos formas de las notas (2.5), cada una con
los dos kernels y los dos firmwares, y se miró cuadro por cuadro qué hay
en pantalla entre el último cuadro de Plymouth y LightDM:

| Cierre | Arranques | Con la consola de texto a la vista | Negro entre Plymouth y LightDM |
|---|---:|---:|---:|
| Al final de la etapa 1 de runit (`plymouth quit --retain-splash`) | 16 | 0 | ~0,7 a 1,4 s |
| Lo cierra LightDM | 16 | 3 | ~0,3 a 1,4 s |

(Cuatro corridas: ext4 en 50609986277 y 50611517974, LUKS en 50619505226
y 50622109519; cuatro arranques de cada forma en cada una.) Con el cierre
de LightDM, con el kernel 6.12 se vio `pulso-prueba login:` (la consola
de `agetty`) unos 0,3 s antes de LightDM: en BIOS en las dos corridas de
ext4 y en UEFI en la última de LUKS. Al final de la etapa 1, `agetty` todavía no
escribió nada cuando Plymouth se va, y la pantalla queda negra hasta que
LightDM pinta. **Pulso cierra Plymouth al final de la etapa 1**, con un
archivo en `/etc/runit/core-services/` como el de la prueba. El segundo
de negro se mira en la fase 1, con el tema definitivo y en una máquina
real. (Hecho el 30-12-2026: se cierra en el mismo momento, pero sin
`--retain-splash`; plan, sección 18.)

**El aviso: fondo a medias con el kernel 6.12.** Con `linux-lts` (6.12),
Plymouth pinta su fondo solo detrás de los dibujos y el resto de la
pantalla queda negro, en casi todos los cuadros de cada arranque
(22 de 23 en ext4; con LUKS, todos los cuadros de los arranques con
6.12). Con 6.18 pasó en un solo cuadro por arranque, como mucho. La
sospecha es el traspaso del framebuffer del firmware (`efifb` o `vesafb`)
al controlador DRM (`bochs` en QEMU): Plymouth empieza sobre el primero y,
cuando llega el segundo, solo repinta lo que cambia. En una máquina real
pasa lo mismo con `amdgpu`, `i915` o `nouveau`, y 6.12 es el kernel de
respaldo y el de las Kepler, así que no se puede dejar así. Para la fase
1, en este orden: que el tema vuelva a pintar todo el fondo cada tanto, y
si no alcanza, empaquetar un Plymouth más nuevo en el repositorio de
Pulso (las notas 2.5 ya lo preveían).

### Aparte: `elogind` y `polkitd` caídos

En unos cuantos arranques de las
primeras corridas, `sv status` daba `elogind` o `polkitd` como `down: 0s,
want up`. El agente lo aclaró: había un `elogind-daemon` hijo de PID 1,
lanzado por D-Bus (su archivo de activación dice `elogind --daemon`)
cuando LightDM lo pidió antes de que runit lo levantara; la copia de runit
no consigue su nombre en el bus, sale y `runsv` la vuelve a lanzar cada
segundo, para siempre. Lo mismo con `polkitd`. Void, por defecto, no
activa esos servicios: los arranca D-Bus. Sin los servicios de runit, en
los 8 arranques de la última corrida hubo una sola copia de cada uno y
`elogind` vio `seat0` con la sesión de LightDM. `elogind` monta solo su
cgroup (lo que hacía `elogind.wrapper`) y `/run` ya es tmpfs.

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
- Tiempos: la instalación, unos 5 min con ext4 y 5,5 min con LUKS; los
  ocho arranques, 3,5 min con ext4 y 4,5 min con LUKS.
- Para iterar sobre un arreglo, el flujo se lanza a mano reusando la ISO
  y `pulso-calamares` de una corrida anterior y solo con el esquema que
  falla: 13 min en vez de una hora. Las marcas en la consola serie
  (initramfs y etapa 1 de runit, con la lista de procesos si algo se
  traba) dicen dónde se quedó un arranque sin ver la pantalla.
- Los temas de Plymouth se pueden probar sin QEMU: Plymouth con el
  renderizador X11 en Xvfb (LEEME de la prueba).

## 7. Cambios que salen de aquí

| Dónde | Cambio |
|---|---|
| Plan, 2.3 (`--post-copia`) | `rd.luks.uuid=` de cada línea de `/etc/crypttab` en `GRUB_CMDLINE_LINUX` |
| Plan, 2.3 (`--post-copia`) | `/etc/fstab` ordenado por punto de montaje, para el `mount -a` de runit |
| Plan, #22 | `elogind` y `polkitd` sin servicio de runit: los arranca D-Bus |
| Fase 1, tema `pulso` | Bajar la memoria de los cuadros de la luz (el de prueba usa ~28 MiB en el initramfs) |
| Plan, sección 11, y notas 2.5 | Plymouth se cierra al final de la etapa 1 de runit (`plymouth quit --retain-splash`), no desde LightDM |
| Plan, fase 1 (tema `pulso`) | Fondo a medias con 6.12: el tema repinta todo el fondo; si no alcanza, Plymouth más nuevo en el repositorio de Pulso |
| Notas 1.1 | `localeGenPath`, `guessLayout: false`, `entropy-files: []` y `restartNowCommand` sin `systemctl` |
| Fase 1, `pulso-calamares` | Parche para los botones en inglés de la primera pantalla |

## Pendiente de la fase 0

- **Julián:** F0-14, la GT 740 real con la ISO de prueba y el
  `nvidia470` de Pulso. Hecha el 29-12-2026: pasa
  ([cierre](README.md#cierre-29-12-2026)).
