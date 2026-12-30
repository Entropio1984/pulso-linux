# Notas de implementación para la fase 0 de Pulso Linux (corregidas)

Acompañan a [plan-pulso-linux.md](plan-pulso-linux.md) (revisión 3.3). Son
condiciones concretas que hay que cumplir y probar en la **fase 0**,
antes de pasar a la fase 1.

- **Origen:** notas de Julián del 17-12-2026, revisadas punto por punto.
- **Verificado contra:** código de Calamares (`machineid`,
  `shellprocess`), de xbps (`lib/conf.c`, `lib/pkgdb.c`), plantillas de
  `void-packages` (`grub`, `dkms`, `mutter`, `plasma-workspace`) y el
  código de Lázaro (`lazaro-kernel`, módulos de Calamares).
- **Marcas:** ✅ correcto tal cual · ✏️ correcto con un cambio ·
  ❌ habría fallado tal cual. La sección final resume los cambios.

---

## 1. Instalador, Calamares y `chroot`

### 1.1 Secuencia de módulos en `settings.conf` ✏️

```
1. partition → mount → unpackfs
2. machineid → fstab → locale → keyboard → hwclock
3. pulsoextras   (pulso-install --post-copia, dentro del chroot)
4. users → displaymanager → bootloader → umount
```

Cambios respecto a la nota original:

- **Sin `localecfg`.** Ese módulo escribe `/etc/locale.gen`, que en Void
  no existe ni se usa. Las locales las escribe `--post-copia` (ver más
  abajo). `locale` se queda: su trabajo pone la zona horaria
  (`/etc/localtime`) y guarda el idioma elegido en Global Storage.
- **`keyboard` se queda**, porque escribe la configuración de teclado de
  Xorg. Lo que escribe para la consola (`/etc/vconsole.conf`) Void no lo
  lee: `--post-copia` pone `KEYMAP` en `/etc/rc.conf`.
- **`machineid` va configurado así** (ver 1.2): `systemd: false`,
  `dbus: false`, solo `entropy-files`. Con `systemd: true`, el módulo
  llama a `systemd-machine-id-setup`, que en Void no existe, y la
  instalación se detiene con un error.
- **Grupos del usuario (`users.conf`):** ajustarlos a los grupos de Void
  (`wheel`, `audio`, `video`, `input`, `optical`, `storage`, `scanner`,
  `lp`, `network`, `bluetooth`) y comprobarlos contra `/etc/group` de la
  live en la fase 0. Sin `sudoersGroup`: la elevación va por polkit, que
  en Void ya trata a `wheel` como administrador.
  **Resultado de la fase 0** ([informe](fase-0/informe.md)): existen
  todos menos `bluetooth`, que lo crea el paquete `bluez`. En
  `users.conf`, `bluetooth` va con `must_exist: false` o se agrega
  después de instalar `bluez`.
- **Resultado de la segunda parte**
  ([informe](fase-0/informe-segunda-parte.md)): la secuencia funciona
  como está, con estos ajustes: `localeGenPath: /etc/default/libc-locales`
  en `locale`; `guessLayout: false` en `keyboard` (si no, `es_CO` elige el
  teclado de España); `entropy-files: []` en `machineid` (Void usa
  `seedrng`); `locale`, `keyboard` y `users` en `show`; la secuencia
  termina en la pantalla `finished` (si no, `quit-at-end` no cierra
  Calamares), con `restartNowCommand` sin `systemctl`. `bluetooth` con
  `must_exist: false` funciona: Calamares lo crea. El módulo `fstab`
  escribe en el orden del disco: `--post-copia` lo ordena por punto de
  montaje para el `mount -a` de runit.

Se mantienen las dos precisiones de la nota original:

- **Idioma del sistema frente al idioma del instalador:** nunca `${LANG}`
  (es el de la interfaz de Calamares). `pulsoextras` lee el idioma
  elegido desde Global Storage (`localeConf`) y se lo pasa a
  `--post-copia` como argumento.
- **Locales en Void:** `/etc/default/libc-locales` (procesado con
  `xbps-reconfigure -f glibc-locales`) dice qué locales se generan;
  `/etc/locale.conf` dice el `LANG` del sistema. `--post-copia` y
  `pulso-language` escriben los dos.

### 1.2 `machine-id` único por instalación ✏️

- No heredar el `/etc/machine-id` de la live.
- **Borrar primero** `/etc/machine-id` y `/var/lib/dbus/machine-id` del
  destino, y después `dbus-uuidgen --ensure=/etc/machine-id`.
  **Cambio:** `--ensure` **conserva** un identificador válido que ya
  esté: sin borrar antes, todas las instalaciones de la misma ISO
  tendrían el mismo `machine-id`.
- `/var/lib/dbus/machine-id`: enlace simbólico a `/etc/machine-id`.
- Lo hace `--post-copia`, no el módulo `machineid` de Calamares (ver 1.1).
- **Prueba:** dos instalaciones seguidas en QEMU dan identificadores
  distintos, de 32 caracteres hexadecimales en minúscula.

### 1.3 `resolv.conf` y progreso de la compilación DKMS ✏️

**Red en el `chroot`** ✅. Copiar el contenido efectivo (`cp -L`) del
`/etc/resolv.conf` de la live al destino, guardando antes el original
del destino tal cual (`cp -P`, puede ser un enlace). Restaurarlo con
`trap ... EXIT`. Como `trap` no corre si Calamares mata el proceso con
`SIGKILL`, `--post-copia` además **restaura al empezar** cualquier copia
guardada que haya quedado de un intento anterior.

**Tiempo límite** ✏️. 900 segundos no alcanzan. En la Ligera,
`--post-copia` también **descarga** escritorios (Plasma por red
lenta), además de compilar la 470 (unos 5 minutos en un equipo viejo).
Usar el valor que Lázaro ya probó: **10.800 segundos**
(`shellprocess-ajustes.conf`). El valor por defecto de `shellprocess`
son 30 segundos.

**Progreso real** ✏️. `pulsoextras` pasa a ser un **módulo de Python**
(como `lazaroextras` en Lázaro) que lanza `--post-copia` y lee de su
salida líneas con un formato fijo, por ejemplo
`PULSO-PROGRESO 45 Preparando el controlador de la tarjeta gráfica`.
Con eso llama a `libcalamares.job.setprogress()` y cambia el texto de la
barra. Un `shellprocess` no puede mostrar avance.

### 1.4 Qué hace de verdad `xbps-reconfigure -f linuxX.Y` ✏️

Es cierto que corre **todos** los ganchos de `/etc/kernel.d/`. Lo que ya
se pudo comprobar leyendo las plantillas de Void:

- `10-dkms` **no recompila** si el módulo ya está compilado para ese
  kernel (mira `dkms status ... ": built"`).
- `50-grub` **no hace nada** si `/boot/grub` no existe todavía; solo
  llama a `grub-mkconfig` cuando el directorio existe.

**Cambio:** para el paso 9 de `--post-copia` (rehacer el initramfs),
llamar a dracut directamente para cada kernel instalado
(`dracut --force /boot/initramfs-VERSION.img VERSION`, que es lo que hace
el gancho `20-initramfs`) en vez de `xbps-reconfigure -f linuxX.Y`. Así
no corren `50-grub` ni `60-pulso-kernel` a destiempo.

**Fase 0:** comprobar si la SquashFS de la live trae `/boot/grub`. Si lo
trae, `50-grub` sí correría dentro del `chroot`: entonces se borra en el
paso 2 de `--post-copia` (limpieza de la live).

---

## 2. Candados, xbps y kernels

### 2.1 Candado con descriptor heredado ✏️

✅ Correcto: `flock(2)` va con la *descripción de archivo abierto*. Un
hijo que vuelve a abrir `/run/pulso-pkg.lock` se bloquea contra su padre.

✏️ **Falta un límite:** `pkexec` marca para cerrar todos los descriptores
desde el 3 antes de ejecutar el programa. Un descriptor **no cruza
`pkexec`**. Por eso:

- El candado lo toma **siempre el motor que ya corre como root**
  (después de `pkexec`), nunca la ventana. La ventana solo muestra
  "esperando a otro programa".
- Dentro del motor, el descriptor fijo (por ejemplo, el 9) se hereda a
  los hijos. Cada hijo comprueba si el 9 está abierto y coincide en
  `(st_dev, st_ino)` con `/run/pulso-pkg.lock`. Solo si no coincide abre
  el archivo y llama a `flock`.
- **Prueba de la fase 0:** que el descriptor efectivamente no llegue a
  través de `pkexec` en Void.

### 2.2 Prioridad del repositorio de Pulso ✏️

Leído en `lib/conf.c` de xbps. El orden **no** es una sola lista
alfabética:

1. Primero, **todos** los `*.conf` de `/etc/xbps.d/`, en orden alfabético.
2. Después, los de `/usr/share/xbps.d/` cuyo nombre no apareció en
   `/etc/xbps.d/`.

Consecuencias:

- Mientras los repositorios de Void sigan en `/usr/share/xbps.d/`,
  cualquier archivo de Pulso en `/etc/xbps.d/` ya va primero.
- Pero `pulso-mirrors` **copia** los de Void a `/etc/xbps.d/` (#50 del
  plan). Desde ese momento manda el orden alfabético dentro de `/etc`.
  Por eso la nota tiene razón: el archivo se llama **`00-pulso.conf`**,
  que va antes de `00-repository-main.conf` (`p` < `r`).
  `00-repository-pulso.conf` iría después (`p` > `m`).
- Lo mismo vale para el `noextract` (#14 del plan): la regla general en
  `10-pulso-trim.conf` y las excepciones de idioma en
  `11-pulso-language.conf`, los dos en `/etc/xbps.d/`.
- **Prueba:** `xbps-query -L` lista primero el repositorio de Pulso,
  antes y después de cambiar de espejo.

### 2.3 `GRUB_DEFAULT=saved`, dos kernels a la vez y confirmación gráfica ✅ con detalles

**`saved_entry` explícito** ✅. Void trae `GRUB_DEFAULT=0`; Pulso pone
`saved` e inicializa `saved_entry` al instalar. Detalle: en GRUB los
kernels que no son el primero quedan dentro del submenú "opciones
avanzadas", así que el identificador tiene la forma
`submenú>entrada`. `lazaro-kernel` ya lo resuelve así: se reutiliza su
código. `pulso-cleaner` nunca borra el kernel de `saved_entry`.

**Actualización de los dos kernels en una transacción** ✅. Política de
candidato único: el arranque de prueba es solo para el kernel
principal. El de respaldo se actualiza sin `grub-reboot`.

**Confirmación gráfica (nivel 2)** ✅ con criterio concreto. Hay un
servidor Xorg o un compositor Wayland vivo (el del gestor de sesión) y
sigue vivo después de 30 segundos. Si el equipo usa NVIDIA, además el
módulo `nvidia` está cargado **y** ese servidor gráfico lo está usando.
No basta con que el servicio `lightdm` esté arriba.

### 2.4 Probar dracut con cada forma de particionar ✏️

✅ La regla: si un esquema no tiene prueba automática, no se ofrece.

✏️ Decisión concreta para la versión 1:

- **Se ofrece:** ext4 (por defecto) y **ext4 cifrado con LUKS**, con
  `/boot` ext4 aparte. Cada uno con su prueba en QEMU (BIOS y UEFI).
- **No se ofrece:** Btrfs, LVM ni RAID. En `partition.conf` se limitan
  los sistemas de archivos a ext4 (y FAT32 para la partición EFI).
- **Fase 0:** comprobar qué deja hacer igual el particionado **manual**
  de Calamares (por ejemplo, crear un grupo LVM). Si no se puede
  bloquear, `--post-copia` detecta el esquema, **desactiva el arranque
  de prueba** y avisa (#52 del plan).

### 2.5 Pantalla de arranque con Plymouth (agregado en la rev. 3.3)

No venía en las notas originales: Plymouth entró al plan el 20-12-2026
(sección 11 del plan). Lo que la fase 0 tiene que confirmar en Void,
porque Void no lo resuelve:

- **Cierre.** Ni `plymouth` (22.02.122) ni `runit-void` cierran
  Plymouth. Probar las dos formas: al final de la etapa 1 de runit con
  `plymouth quit --retain-splash`, o desde el servicio del gestor de
  sesión. Gana la que deja ver LightDM sin pantalla negra ni la consola
  de texto encima, en BIOS y en UEFI.
- **Contraseña de LUKS.** El módulo `crypt` de dracut la pide por
  Plymouth cuando está en pie. El tema tiene que dibujar el pedido
  (`Plymouth.SetDisplayPasswordFunction`) y la clave tiene que entrar
  con el teclado latinoamericano (`la-latin1`) del initramfs.
- **Tema de prueba:** el de Lázaro sirve para la fase 0, con un pedido
  de contraseña agregado; el dibujo definitivo es de la fase 1.
- Si la 22.02.122 falla en algo de esto, se evalúa empaquetar una
  versión más nueva en el repositorio de Pulso.

**Resultado** ([informe](fase-0/informe-segunda-parte.md)): el tema carga
desde el initramfs con los dos kernels; la clave con ñ y @ entra con
`la-latin1` (dracut lo toma de `KEYMAP` en `/etc/rc.conf`). **Cierre
elegido: al final de la etapa 1 de runit**, en 8 de 8 arranques sin la
consola a la vista y con ~1 s de negro antes de LightDM. Desde LightDM
deja ~0,4 s de negro, pero en BIOS con 6.12 asomó `login:`. Con 6.12,
Plymouth 22.02 pinta su fondo solo detrás de los dibujos: lo resuelve el
tema de la fase 1 o un Plymouth más nuevo. (Lo resolvió el tema; y el
cierre quedó en el mismo lugar, pero sin `--retain-splash`: plan, sección
18.)

---

## 3. Hardware: Broadcom y NVIDIA

### 3.1 Broadcom precompilado ✏️

✅ El módulo precompilado solo carga en el kernel **exacto** para el que
se compiló. La CI lo compila para **los dos kernels que lleva la ISO**
(`linux` y `linux-lts`), y el paquete trae su lista negra (`b43`, `bcma`,
`ssb`), su `modules-load.d` y su `depmod`.

✏️ **Sin `conflicts` con `broadcom-wl-dkms`.** Con un conflicto
declarado, xbps se negaría a instalar el DKMS mientras el precompilado
siga ahí, que es justo el momento en que hace falta tener los dos. Mejor
así:

- El precompilado va en `/usr/lib/modules/VERSION/extra/pulso/`. El de
  DKMS queda en `updates/`, que `depmod` busca primero. Pueden convivir
  y gana el DKMS.
- ✏️ **No instalar `broadcom-wl-dkms` en `pulso-fixes --antes`.** En un
  sistema *rolling* con el repositorio ya avanzado, instalar un paquete
  nuevo **antes** de `-Su` arrastra dependencias nuevas (compilador,
  cabeceras), y eso es una actualización parcial. Va **en la misma
  transacción**: `pulso-fixes --antes` solo anota qué paquetes agregar,
  y `pulso-updater` ejecuta
  `xbps-install -Su broadcom-wl-dkms linux-lts-headers`.
  ⚠️ Corregido en la revisión 3.6 del plan: con nombres de paquetes, `-Su`
  no actualiza el sistema y falla si alguno no está instalado.
- `pulso-fixes --despues` **quita el precompilado** cuando el DKMS ya
  está compilado para el kernel en uso. Y `pulso-cleaner` lo quita
  **antes** de borrar su kernel con `vkpurge`. Si no, `vkpurge` borraría
  archivos que xbps cree que siguen instalados.

### 3.2 *Hold* de `linux-lts` y escritorios en Kepler ✏️

**Vigilar el *hold*** ✅. `pulso-fixes` revisa en cada actualización si
la serie retenida sigue en el índice de Void y si recibió versiones
nuevas en los últimos 60 días. Si no, avisa en la ventana del
actualizador, con el botón para pasar a modo gráfico seguro y quitar el
*hold*.

> **Superado (17-12-2026):** Pulso soporta solo Plasma, XFCE y LXQt, así que GNOME ya no está en el plan. Plasma sigue sin ofrecerse en Kepler ni en modo seguro (es solo Wayland). Lo que sigue queda como registro.

**GNOME y Plasma en Kepler** ✏️. La nota tiene razón: GNOME todavía
tiene sesión X11 **en Void**. Lo verifiqué: Void trae GNOME 48.7 (con
X11) y Plasma 6.8.4 (solo Wayland). La razón para no ofrecer GNOME en
Kepler ni en modo seguro cambia:

- La próxima versión de GNOME que llegue a Void ya no tendrá X11. En un
  sistema *rolling*, esa **actualización normal dejaría sin escritorio**
  a quien tenga una Kepler con GNOME. Ofrecerlo hoy es prometer algo que
  se rompe solo.
- Sin controlador 3D, GNOME compone por software y va lento.
- Además, en la fase 4 hay que validar GNOME con `elogind` y runit, sin
  systemd, en cualquier tarjeta.

---

## 4. Lista de pruebas de la fase 0 (sumada al plan)

| # | Prueba | Pasa si |
|---|---|---|
| F0-1 | `void-mklive` en GitHub Actions | ISO arranca en QEMU, BIOS y UEFI |
| F0-2 | Calamares con la secuencia 1.1 | instala sin `localecfg`; `machineid` sin systemd no falla |
| F0-3 | `machine-id` | dos instalaciones dan identificadores distintos y válidos |
| F0-4 | `resolv.conf` | queda igual que antes tras éxito, error y cancelación |
| F0-5 | Progreso | la barra avanza y el texto cambia durante la compilación DKMS |
| F0-6 | Ganchos en el `chroot` | `50-grub` no corre antes de `bootloader`; `10-dkms` no compila dos veces |
| F0-7 | Candado | el descriptor no cruza `pkexec`; un hijo del motor no se bloquea |
| F0-8 | Orden de repositorios | `00-pulso.conf` primero, antes y después de cambiar de espejo |
| F0-9 | `nvidia470` de Pulso | se instala en lugar del de Void, incluido `-libs-32bit` |
| F0-10 | ABI de Xorg | 470 y 580 cargan con el `xorg-server` de Void |
| F0-11 | GRUB | `saved_entry` con forma `submenú>entrada`; `grub-reboot` y vuelta atrás en ext4 y en LUKS |
| F0-12 | Particionado manual | se sabe qué esquemas permite y el aviso funciona |
| F0-13 | `noextract` | `xbps-query -o` encuentra o no los archivos no extraídos; los `.mo` aparecen tras la excepción |
| F0-14 | GT 740 real | con `linux-lts`, `nvidia470` e `ibt=off`, NVIDIA dibuja el escritorio a la resolución del monitor; si nadie confirma la imagen, vuelve solo al modo seguro |
| F0-15 | Tamaño | primera medición de la Ligera con XFCE + LXQt |
| F0-16 | Plymouth (rev. 3.3) | el tema carga desde el initramfs de dracut; el pedido de LUKS se ve y abre el disco con `la-latin1`; Plymouth se cierra y LightDM aparece, en BIOS y UEFI |

---

## 5. Resumen de lo que cambié respecto a las notas originales

| Punto | Cambio | Por qué |
|---|---|---|
| 1.1 | Quitar `localecfg`; `machineid` con `systemd: false` | `localecfg` escribe `/etc/locale.gen` (no existe en Void); con `systemd: true`, `machineid` llama a `systemd-machine-id-setup` y falla |
| 1.1 | Grupos de Void en `users.conf`, sin `sudoersGroup` | La elevación va por polkit |
| 1.2 | Borrar antes de `dbus-uuidgen --ensure` | `--ensure` conserva un identificador existente: todas las instalaciones tendrían el mismo |
| 1.3 | Tiempo límite de 10.800 s, no 900; restaurar también al empezar | Descargas de la Ligera; `trap` no corre con `SIGKILL` |
| 1.4 | dracut directo en vez de `xbps-reconfigure -f linuxX.Y` | Evita correr `50-grub` y `60-pulso-kernel` a destiempo |
| 2.1 | El candado lo toma el motor root, no la ventana | `pkexec` no deja pasar descriptores |
| 2.2 | Explicado el orden real de xbps (`/etc` primero, después `/usr/share`) | Confirma la nota y la extiende al `noextract` |
| 2.4 | Versión 1: ext4 y ext4 + LUKS; sin Btrfs, LVM ni RAID | Lo que no se prueba no se ofrece |
| 3.1 | Sin `conflicts`; DKMS en la misma transacción que `-Su` | Un conflicto impide la transición; instalar antes de `-Su` es una actualización parcial |
| 3.2 | Motivo de excluir GNOME: la próxima actualización le quitaría X11 | Void tiene GNOME 48.7 (con X11) hoy; Plasma 6.8.4 ya es solo Wayland |
