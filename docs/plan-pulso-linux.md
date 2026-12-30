# Pulso Linux: plan de trabajo corregido

Revisión de la especificación "Pulso Linux, base Void glibc" contra el
estado real de Void Linux y contra el código de Lázaro Linux.

- **Fecha:** 17-12-2026.
- **Fuente de la verificación de paquetes:** árbol `void-packages`
  (commit `b0e79af`, 17-12-2026), leído plantilla por plantilla.
- **Código de Lázaro revisado:** `lazaro-linux` (main, PR #168),
  `alpine-desktop-setup` (PR #57), `lazaro-nubes`. El repositorio
  `pulso-linux` estaba vacío el 17-12-2026; la fase 0 empezó el
  19-12-2026 (PR 1).
- **Estado:** fase 0 cerrada (29-12-2026); fase 1 en marcha. Revisión 3.11 (30-12-2026): **la ISO Ligera** (sección 19). Revisión 3.10 (30-12-2026): **la pantalla de arranque definitiva y qué se ve si algo falla** (sección 18). Revisión 3.9 (30-12-2026): **lo que cambió al escribir `pulso-base` y XFCE** (sección 17). Revisión 3.8 (29-12-2026): **notas de la fase 1** (sección 16). Revisión 3.7 (29-12-2026): **el 470 exige `modeset=1` desde Linux 6.12, y NVIDIA y la vuelta sola pasan en la GT 740 real** (sección 15). Revisión 3.6 (23-12-2026): **la GT 740 real y la ISO que envejece** (sección 14). Revisión 3.5 (20-12-2026): **resultados de la segunda parte de la fase 0** (sección 13). Revisión 3.4 (20-12-2026): **resultados de la primera parte de la fase 0** (sección 12). Revisión 3.3 (20-12-2026): **pantalla de arranque con Plymouth** (sección 11). Revisión 3.2 (17-12-2026): **tres escritorios soportados, Plasma, XFCE y LXQt** (sección 10). la sección 8 dice qué cambió en la revisión 3; los detalles de implementación de la fase 0 están en [notas-fase-0.md](notas-fase-0.md) (sección 9 de este plan). Las filas afectadas ya están corregidas en su lugar.

---

## 0. Resumen en cinco líneas

1. La especificación es **viable** sobre Void glibc. La base (runit, xbps,
   dracut, zramen, earlyoom, socklog, PipeWire, Calamares con backend
   `xbps`) existe y funciona sin systemd.
2. Hay **errores de nombres de paquete** que romperían la compilación
   (`vkpurge`, `libva-nvidia-driver`, `pipewire-pulse`, `pipewire-alsa`,
   `wsdd`, `brlaser`, `mesa-vdpau`) y **una tabla NVIDIA desactualizada**:
   en Void, `nvidia` (620) ya solo sirve para Turing en adelante y las
   Maxwell/Pascal/Volta van con `nvidia580`.
3. Faltan **piezas de Lázaro que son el corazón del proyecto** y que la
   especificación no lleva a Pulso: la configuración de los escritorios
   (que en Pulso va **dentro de los paquetes**, no en un script de
   postinstalación; ver #61), los **arreglos** para equipos ya instalados,
   el cambio de idioma, el modo gráfico seguro de la sesión live y el
   instalador de texto de respaldo.
4. Faltan **tres problemas de Void** que el usuario común sí sufriría:
   no hay cron (el `fstrim` semanal y la limpieza periódica no correrían),
   no arranca con **Secure Boot** encendido (no hay `shim`), y no sincroniza
   la hora por defecto.
5. La hoja de ruta se reordena para tener **una ISO instalable de punta a
   punta en la fase 1** (aunque sea con un solo escritorio) y para portar
   el código de Lázaro en vez de reescribirlo.

---

## 1. Cambios respecto a la especificación (y por qué)

Cada fila dice qué decía la especificación, qué cambia y por qué. Las
marcadas **[error]** romperían algo si se implementan tal cual; las
**[mejora]** son decisiones mejores; las **[falta]** son cosas que no
estaban.

### 1.1 Nombres de paquetes y herramientas

| # | Especificación | Corrección | Justificación |
|---|---|---|---|
| 1 | Paquete `vkpurge` | **[error]** `vkpurge` es un script dentro de `base-files`, no un paquete. | Está en `srcpkgs/base-files/files/vkpurge`. Ya viene instalado. |
| 2 | `libva-nvidia-driver` | **[error]** En Void se llama `nvidia-vaapi-driver`. | Nombre en `void-packages`. |
| 3 | `pipewire-pulse`, `pipewire-alsa` | **[error]** No existen. `pipewire` ya trae el servidor PulseAudio; ALSA va con `alsa-pipewire`. Bluetooth: `libspa-bluetooth`. Prioridad de tiempo real: `rtkit`. | Plantilla `srcpkgs/pipewire`: `pipewire-pulse` es un archivo `.desktop` y una configuración de ejemplo, no un paquete. |
| 4 | `wsdd` | **[error]** En Void es `wsdd-native` (la versión en C). | No hay `wsdd` ni `wsdd2`. |
| 5 | `brlaser` | **[error]** En Void es `brother-brlaser`. | |
| 6 | `epson-inkjet` | **[error]** `epson-inkjet-printer-escpr`. | |
| 7 | VDPAU (`mesa-vdpau`) | **[error]** No existe en Void actual. Solo VA-API. | Mesa quitó su soporte VDPAU; Firefox, Chromium y mpv usan VA-API. |
| 8 | `intel-media-driver` para Intel | **[falta]** Agregar `libva-intel-driver` para Intel anteriores a Broadwell (2014). | `intel-media-driver` solo cubre Broadwell en adelante. Los equipos viejos, que son el público de Lázaro, quedan sin aceleración de video si no. |
| 9 | `nvidia-libs-32bit` "en multilib" | **[error]** Está en `void-repo-multilib-nonfree`, no en `multilib`. Hay que activar ese tercer repositorio. | Es un subpaquete de un paquete `nonfree`. |
| 10 | `hplip` + "soporta nativamente el plugin cerrado de HP" | **[error]** `hplip-plugin` es `restricted=yes`: Void **no lo publica** en sus repositorios y Pulso tampoco puede meterlo en la ISO Completa. glibc solo hace que el plugin funcione; hay que bajarlo de HP al configurar la impresora (`hp-plugin`), con aviso de licencia. | `srcpkgs/hplip-plugin/template`: `restricted=yes`. Lo mismo pasa con `b43-firmware`. |
| 11 | `void-mklive` como paquete | **[aclaración]** Es un repositorio aparte (`void-linux/void-mklive`), no un paquete. Su documentación avisa que **no está garantizado en contenedores ni fuera de Void**. | Afecta al diseño de la CI (ver 1.7). |
| 12 | `power-profiles-daemon` | Correcto: tiene servicio runit en Void. | |
| 13 | `zramen` | Correcto (1.0.1, servicio runit con `/etc/sv/zramen/conf`). | |

### 1.2 Base del sistema (sección 2 de la especificación)

| # | Especificación | Corrección | Justificación |
|---|---|---|---|
| 14 | `noextract` deja solo inglés y el idioma elegido; `lazaro-traducciones` "desaparece" | **[corregido en rev. 2 y 3]** Los idiomas de Pulso (`en*`, `es*`, `pt*`) **quedan siempre extraídos**; el recorte agresivo de idiomas solo se aplica con disco < 32 GB. Para un idioma recortado, `pulso-language`: (1) exige antes la actualización completa (`xbps-install -Su`) y avisa que necesita internet y una descarga pesada; (2) **escribe de forma permanente** la excepción (`noextract=!/usr/share/locale/fr/*`) en `/etc/xbps.d/11-pulso-language.conf`, que se lee **después** de la regla general (`10-pulso-trim.conf`), porque en xbps el `!` niega la coincidencia **anterior**; (3) reinstala con `xbps-install -f` los paquetes dueños de archivos en `/usr/share/locale`; (4) **comprueba que los `.mo` existen de verdad** (prueba automática). La excepción no se quita después. Las traducciones de las herramientas Pulso (`.po`, `texto.sh`) siguen haciendo falta. | Reinstalar con `-f` en un sistema *rolling* sin actualizar antes falla sin red o fuerza una actualización parcial. `xbps-install -f` respeta `noextract`: sin la excepción termina bien sin extraer nada. Semántica del `!` verificada en `xbps.d(5)`. **Fase 0:** comprobar si `xbps-query -o` encuentra archivos que `noextract` no extrajo; si no, buscar los dueños con `xbps-query -R`. |
| 15 | `noextract` para doc, gtk-doc, info, locale | **[mejora]** Agregar `/usr/share/help/*` (ayuda de GNOME, pesa mucho) y `/usr/share/man/*` solo en la edición de escritorio. No tocar `/usr/share/licenses` ni `/usr/share/locale/locale.alias`. | Mismo ahorro, sin romper `gettext`. |
| 16 | zram: `lz4` en equipos viejos y `zstd` en modernos | **[mejora]** `zstd` **por defecto en todos**; `lz4` solo como opción del Afinador. | Con poca RAM importa más la compresión (más memoria efectiva) que la velocidad. Lázaro ya usa `zstd` en todos y está probado en un Sempron de un núcleo (HP CQ50). El kernel de Void trae `CRYPTO_ZSTD=y` integrado; `lz4` es módulo. |
| 17 | `sysctl`: swappiness, page-cluster, vfs_cache_pressure | **[mejora]** Mantener, y sumar lo del Afinador de Lázaro: **Multi-Gen LRU con `min_ttl_ms`** (se escribe en `/sys/kernel/mm/lru_gen/min_ttl_ms` desde un servicio de arranque, **no** es un `sysctl`), `dirty_bytes` y `dirty_background_bytes` **proporcionales a la RAM**, y páginas gigantes en `madvise`, que en el kernel de Void ya vienen así (rev. 3.9). `min_ttl_ms` configurable en `pulso-tuning`: el valor (1000 en Lázaro) se mide con presión real en 2 GB, donde puede adelantar el OOM (rev. 3). | Verificado: el kernel de Void trae `LRU_GEN=y` y `LRU_GEN_ENABLED=y`. |
| 18 | dracut: `hostonly=yes`, `compress=lz4` | **[corregido en rev. 2]** Una sola configuración para todos los kernels: `hostonly="yes"`, `hostonly_mode="sloppy"`, `add_drivers+=" ahci nvme sd_mod usb_storage xhci_pci "` y `compress="zstd"` (medir contra `lz4` en un HDD). Sin initramfs genérico aparte. | El gancho de dracut de Void (`/etc/kernel.d/post-install/20-initramfs`) aplica `/etc/dracut.conf.d/*.conf` igual a todos los kernels: la primera actualización del kernel de respaldo pisaría un initramfs genérico. Los controladores básicos de almacenamiento cubren el caso de cambiar el disco de equipo o el modo SATA. |
| 19 | "Retener kernel en uso + 1 anterior mediante `vkpurge`" | **[error]** `vkpurge` **no sirve para eso**. Solo borra versiones cuyos archivos ya no pertenecen a ningún paquete (las que xbps deja en `/boot` al actualizar dentro de una serie), y `vkpurge rm all` borra **todas** salvo la que está corriendo. Las series enteras (`linux6.12` cuando el meta `linux` ya pasó a `linux6.18`) siguen instaladas como paquetes y hay que quitarlas con `xbps-remove`. `pulso-cleaner` necesita su propia lógica: elegir qué versiones quedan y pasarlas una por una a `vkpurge rm VERSION`, y quitar series viejas con `xbps-remove`. | Leído en el script `vkpurge` de `base-files`. |
| 20 | Limpieza "en una tarea periódica", `fstrim` semanal | **[falta]** **Void no trae cron.** Usar `snooze` (sin dependencias) como servicio runit por tarea, **con archivo de marca de tiempo** (`snooze -t /var/cache/snooze/<tarea>`) para que una tarea atrasada corra al volver a encender el equipo (rev. 3). | Los equipos de escritorio pasan apagados justo a la hora programada. |
| 21 | Servicios: `cupsd`, `avahi`, `bluetoothd`, `smbd`, `wsdd` desactivados | **[mejora]** En Void ya están desactivados de fábrica (un servicio solo corre si se enlaza en `/var/service`). Pero **`bluetoothd` debe activarse si hay adaptador Bluetooth**: si no, un teclado o ratón Bluetooth no funciona ni para entrar a la sesión. | Cero consola: la persona no podría llegar a la herramienta gráfica. |
| 22 | (no estaba) | **[falta]** Servicios base en `/var/service`: `dbus`, `NetworkManager`, `socklog-unix`, `nanoklogd`, `zramen`, `earlyoom`, `chronyd` y **un solo gestor de inicio de sesión (LightDM) en la fase 1**. `elogind` (en los 3 escritorios) y `polkitd` **no** van como servicios de runit: los arranca D-Bus cuando alguien los pide (rev. 3.5: con los dos caminos, la copia de runit quedaba reintentando cada segundo). **No** van tampoco: `udevd` (en Void arranca en la etapa 1, desde `/etc/runit/core-services/`, no hay `/etc/sv/udevd`) ni **`acpid`** (con `elogind` compite por la tapa y el botón de encendido) (rev. 3). Los servicios **propios** de Pulso que dependan de otro empiezan con `sv check dbus >/dev/null || exit 1`, como ya hacen los de Void (verificado en `NetworkManager/run`). | Sin `chronyd`, un reloj atrasado rompe HTTPS y xbps. Sin `elogind`, GNOME y Plasma no arrancan. |

### 1.3 Instalador (sección 3)

| # | Especificación | Corrección | Justificación |
|---|---|---|---|
| 23 | "Empaquetar Calamares" como si fuera nuevo | **[mejora]** Lázaro ya compila Calamares 3.4.3 (`paquetes/calamares/APKBUILD`) y tiene un módulo propio (`lazaroextras`). Se convierte en plantilla `xbps-src`. **El proyecto se mudó a Codeberg**: el espejo de GitHub está parado en 3.3.15. Todas sus dependencias existen en Void (Qt6, KF6, `kpmcore`, `yaml-cpp`, `boost`). | Ahorra la parte más difícil. |
| 24 | (no decía cómo) | **[falta]** Calamares **sí tiene backend `xbps`** en su módulo `packages`, pero **no tiene módulo de servicios runit** (solo systemd y OpenRC). Los servicios se activan con un módulo propio (como `lazaroextras`) o `shellprocess`. Por la frontera del #25 (rev. 2), ni `packages` ni los servicios se hacen desde Calamares: los hace `pulso-install --post-copia`. | Leído en el código de Calamares. |
| 25 | Calamares como "instalador gráfico único" | **[corregido en rev. 2]** **Frontera única**, sin código de particionado ni de usuarios duplicado. **Calamares** particiona, descomprime (`unpackfs`), llama con su módulo `pulsoextras` a **`pulso-install --post-copia`**, y después crea el usuario, configura el gestor de sesión e instala GRUB (orden detallado en 2.3, rev. 3). El **instalador de texto** de respaldo (heredero de `lazaro-instalar-texto`, para cuando el escritorio live no abre) hace su propio particionado y copia, y llama **exactamente al mismo `--post-copia`**. El módulo `packages` de Calamares no se usa: los paquetes los instala `--post-copia`. | Lo que hace la instalación, después de copiar, queda en un solo lugar y es igual para las dos caras. |
| 25b | (no estaba) | **[falta, rev. 2]** Como se instala copiando la SquashFS de la live, `--post-copia` tiene que **quitar todos los restos de la live** antes de reiniciar: usuario `anon`, autologin de consola, servicios y configuración de la live (incluidos sus archivos en `/etc/dracut.conf.d/`), y después `xbps-reconfigure -fa`. Es lo que hace `void-installer` en modo local. | Si no, el sistema instalado arranca con el usuario de la live o con el initramfs genérico de la ISO. |
| 26 | (no estaba) | **[falta]** **Secure Boot.** Void no tiene `shim` firmado por Microsoft: la ISO **no arranca** con Secure Boot encendido, y los módulos DKMS (NVIDIA, Broadcom) tampoco cargarían. Para la versión 1: el manual explica cómo apagarlo, con fotos, y el instalador lo detecta (ya lo hace `lazaro-nvidia`, función `secure_boot`) y avisa antes de instalar controladores. Firmar con claves propias (`sbctl`, `mokutil`) queda para después. | Es la primera barrera que encontraría alguien con un portátil de 2018 en adelante. |
| 27 | Live con SquashFS `zstd` | Correcto. `void-mklive` lo admite. Agregar la **zram de la sesión live** (Lázaro ya la tiene: `lazaro-zram`) para que 2 GB alcancen para escritorio e instalador. | |
| 28 | (no estaba) | **[falta]** **Modo gráfico seguro de la sesión live** (heredero de `lazaro-graficas`): si la tarjeta no tiene controlador libre que funcione (GT 740 con `nouveau` cuelga el equipo, según las pruebas de Lázaro), la live arranca con `vesa` (BIOS) o `fbdev` (UEFI) en vez de pantalla negra (rev. 3.9: no con `simpledrm`). | Probado en Lázaro: `docs/nvidia/ARQUITECTURA.md`, sección 7. |

### 1.4 NVIDIA (sección 3.2 y 6.4)

La tabla de la especificación está desactualizada. Lo que hay hoy en Void:

| Paquete | Versión | Módulo | Sirve para |
|---|---|---|---|
| `nvidia` | 620.85.02 | **solo abierto** (`kernel-open`) | Turing, Ampere, Ada, Blackwell (RTX 20 a 50, GTX 16) |
| `nvidia580` | 580.196.11 | cerrado | Maxwell, Pascal, Volta (GTX 745/750 a 1080 Ti, Titan V). Es la última rama para ellas. |
| `nvidia470` | 470.256.02 | cerrado | Kepler (GT 710/730/740, GTX 600/700 salvo 745/750). Sin soporte de NVIDIA. |
| `nvidia390` | 390.157 | cerrado | Fermi. Abandonado. **No usar.** |

| # | Especificación | Corrección | Justificación |
|---|---|---|---|
| 29 | Maxwell/Pascal/Volta: "`nvidia` o rama heredada" | **[error]** Tienen que ir con `nvidia580`. `nvidia` (620) usa solo el módulo abierto, que no las soporta. | Plantilla `nvidia`: `vcopy "kernel-open/*"`. NVIDIA confirmó que la 580 es la última rama para Maxwell, Pascal y Volta. |
| 30 | Turing+: "`nvidia` o módulo abierto según la rama" | Simplificar: `nvidia` + `nvidia-libs-32bit` (en Void ya es el módulo abierto). | |
| 31 | Kepler: `nvidia470` "si la CPU no tiene conflicto IBT; si no, `nouveau`" | **[mejora]** Con CPU Intel con IBT, arrancar con **`ibt=off`** en vez de caer a `nouveau` (que cuelga una GT 740). **Solo cuando coinciden CPU con IBT y `nvidia470`**, nunca como parámetro general, y queda **registrado y visible en `pulso-diag`** (rev. 3). | El kernel de Void trae `X86_KERNEL_IBT=y`. Es una protección que se apaga: tiene que ser una excepción auditable. |
| 32 | Kepler con "kernel LTS" | **[corregido en rev. 2 y 3]** El `nvidia470` de Void solo trae parches hasta el kernel 6.12. Pulso mantiene un `nvidia470` con los parches de Lázaro (que llegan al 7.4) y los equipos Kepler siguen con el meta **`linux-lts`**, sin fijar serie. **Empaquetado:** mismos nombres que Void (`nvidia470`, `-libs`, `-dkms`, `-gtklibs`, `-opencl`, `-libs-32bit`), el repositorio de Pulso **antes** que los de Void en `/etc/xbps.d/` y, como segunda defensa, **revisión alta** (`revision=100` en adelante). El parche 21 (`nvidia-drm.modeset=1` de fábrica) es obligatorio desde Linux 6.12 (rev. 3.7, sección 15). **Protección de los equipos ya instalados:** la CI compila contra cada kernel nuevo y bloquea publicaciones; si Void cambia `linux-lts` de serie antes de que el parche esté listo, `pulso-fixes --antes` pone `xbps-pkgdb -m hold linux-lts` **solo en equipos con `nvidia470`**, y lo quita cuando llega el paquete compatible. La serie retenida sigue recibiendo sus correcciones, porque es otro paquete (`linux6.12`). | Por defecto xbps toma el paquete **del primer repositorio que lo tenga**, sin mirar versiones (`bestmatching=false`; verificado en `lib/rpool.c` de xbps): el orden basta. La revisión alta cubre a quien active `bestmatching`. La CI protege la ISO, no a los equipos que actualizan desde Void: por eso el *hold*. |
| 33 | Fermi y anteriores | **[falta]** **Política del proyecto:** Fermi y anteriores quedan **sin controlador propietario en la versión 1** (aunque Void tenga `nvidia390`): `nouveau` o modo gráfico seguro (rev. 3). | `nvidia390` está abandonado por NVIDIA y no tiene Vulkan. |
| 34 | Detección "Turing / Maxwell / Kepler" por nombre comercial | **[mejora]** Detectar **por ID PCI**, con las listas de chips soportados que publica NVIDIA en cada versión del controlador. Los nombres engañan: la GTX 750 es Maxwell y la GTX 760 es Kepler. Lázaro ya tiene esa clasificación en `lazaro-graficas` y `lazaro-nvidia`. | |
| 35 | Optimus: "PRIME render offload de serie" | **[mejora]** Los paquetes de Void ya traen `prime-run`. Agregar **ahorro de energía RTD3** (`NVreg_DynamicPowerManagement=0x02`) en Turing en adelante. En portátiles con una NVIDIA anterior a Turing (sin RTD3; también Fermi, que en Pulso no lleva controlador, #33) ofrecer el modo de Lázaro que **apaga la NVIDIA** y deja la integrada (`desktop-postinstall.sh`, bloque 16; probado en un ASUS K53SV). | Sin RTD3 la NVIDIA queda encendida y la batería dura la mitad. |
| 36 | Wayland: `nvidia-drm.modeset=1` | **[mejora]** También `nvidia-drm.fbdev=1`, y los ganchos de suspensión que trae el paquete (`nvidia-suspend`, `nvidia-resume`) conectados a `elogind`, con `NVreg_PreserveVideoMemoryAllocations=1`. Kepler: **solo Xorg**, también con `modeset=1` (rev. 3.7) y sin `fbdev`, que la 470 no tiene. | Sin los ganchos, al volver de suspender la pantalla queda corrupta o negra. |
| 37 | `nvidia-vaapi-driver` para todas | **[error]** Solo con `nvidia`/`nvidia580` (no 470), y Firefox necesita su ajuste propio. | |
| 38 | `pulso-nvidia-watchdog` que revierte tras N fallos | **[corregido en rev. 2 y 3]** Primero **prevenir**. Orden real de los ganchos de Void en `/etc/kernel.d/post-install/`: `10-dkms`, `20-initramfs`, `50-grub`. El gancho de Pulso va después, como **`60-pulso-kernel`**: si `10-dkms` compiló el módulo, programa el arranque de prueba con `grub-reboot`; si no, deja el kernel anterior y avisa con el botón Reparar. **Vuelta atrás según la tarjeta** (rev. 3): el vigilante consulta la generación de la GPU y cae a `nouveau` solo donde es seguro; en Kepler y en las tarjetas marcadas como inseguras, al **modo gráfico seguro** (#28). Condiciones para volver, probadas en la GT 740 real: sección 15 (rev. 3.7). | `nouveau` cuelga una GT 740 (pruebas de Lázaro). |
| 39 | `pulso-nvidia` "mucho más simple que en Alpine (sin sysroot)" | Correcto. Desaparecen `construir-raiz.sh`, `lazaro-actualizar-raiz` y los parches de Debian del sysroot. Lo que se reutiliza: la tabla de decisión, `secure_boot`, el candado, la ventana y la vuelta a `nouveau`. | |

### 1.5 Perfilado de hardware (sección 4)

| # | Especificación | Corrección | Justificación |
|---|---|---|---|
| 40 | Tramos de RAM: ≤2, 4–8, ≥16 GB | **[corregido en rev. 3 y 3.2]** **Tres escritorios** (decisión de Julián, sección 10). **La gráfica manda sobre la RAM.** `< 2 GB` o procesador muy lento: **LXQt**. `2 a < 8 GB`: **XFCE**. `≥ 8 GB` con gráfica que admite Wayland (NVIDIA con `nvidia`/`nvidia580`, AMD o Intel con Mesa): **Plasma**. Con **Kepler, Fermi o modo gráfico seguro**: XFCE (o LXQt con < 2 GB); **Plasma no se ofrece**. La persona puede elegir otro de los tres si es compatible; los incompatibles no se muestran. | Plasma 6.8.4 de Void ya es solo Wayland, y la 470 no hace Wayland en la práctica; sin controlador 3D, Plasma compone por software. |
| 41 | SSD: `none` en NVMe, `mq-deadline` en SATA | **[mejora]** Es lo que el kernel ya elige solo. La regla `udev` solo hace falta para poner **BFQ en discos mecánicos** (el kernel de Void trae `IOSCHED_BFQ=y`). | Menos reglas, menos sorpresas. |
| 42 | `irqbalance` con ≥4 núcleos | **[mejora]** Quitar. En escritorio no aporta y gasta un proceso. | |
| 43 | `preempt=full` | Correcto: el kernel de Void trae `PREEMPT_DYNAMIC=y` (verificado en 6.12 y 6.18). | |
| 44 | `linux-lts` en equipos viejos, `linux` en modernos | **[mejora]** Siempre **dos kernels**: el principal y uno de respaldo de otra serie. Viejo o NVIDIA heredada: `linux-lts` principal (Kepler incluido, ver #32). Moderno: `linux` principal y `linux-lts` de respaldo. Con disco < 32 GB, solo uno. | Sin kernel de respaldo, el arranque de prueba de 6.4 no tiene adónde volver. |
| 45 | Kernel a medida | **[mejora]** **No** portar el kernel Lázaro (`linux-lazaro`) en la versión 1. Existía para tener expropiación completa y quitar lo de servidores; el kernel de Void ya admite `preempt=full`. Ahorra compilar y firmar un kernel en cada versión. | |
| 46 | `noatime` en HDD | Correcto. Mejor `noatime` en todos los discos (también SSD), como ya hace la especificación. | |

### 1.6 Herramientas (sección 5)

| # | Especificación | Corrección | Justificación |
|---|---|---|---|
| 47 | "Python 3 + GTK 3 **o Qt**" | **[decisión]** **GTK 3 + Python 3**, sin Qt. Es lo que usan las 14 ventanas de Lázaro (`gi.require_version("Gtk", "3.0")`); los motores siguen en `sh`. Portar, no reescribir. | Unas 22.000 líneas de código probado. |
| 48 | Tabla de 16 herramientas | **[falta]** No están y hacen falta: **`pulso-postinstall`** (solo lo que de verdad depende del equipo; ver #61), **`pulso-fixes`** (heredero de `lazaro-arreglos`: imprescindible en un sistema *rolling*), **`pulso-language`** (#14), **`pulso-graphics`** (#28), **`pulso-repo`** (heredero de `lazaro-repositorio`), **`pulso-install --post-copia`** e instalador de texto (#25), y el **manual** (`lazaro-manual`). | Sin `pulso-fixes`, un cambio en la instalación nunca llega a los equipos ya instalados (regla de `CLAUDE.md` de Lázaro). |
| 49 | `pulso-updater`: `xbps-install -Su` | **[corregido en rev. 3]** Secuencia fija: (1) `xbps-install -S`, y si hay `xbps` nuevo, `xbps-install -u xbps`; (2) `xbps-install -u pulso-fixes` (paquete aparte, `noarch`, **sin dependencias**: actualizarlo solo no es una actualización parcial); (3) `pulso-fixes --antes` (transiciones de Void, *hold* del #32); (4) `xbps-install -Su`; (5) `pulso-fixes --despues`; (6) Flatpak; (7) aviso de reinicio si cambió el kernel y aviso de **programas que siguen usando librerías viejas** con `xcheckrestart` (de **`xtools-minimal`**, que solo depende de `bash`, `findutils` y `xbps`; `xtools` completo arrastra `git`, `curl` y `make`). El formato de los arreglos gana `# Momento: antes|despues`. **Un actualizador mínimo entra en la fase 1.** **Rev. 3.8:** antes de todo, `xbps-reconfigure -a` (termina una actualización cortada, que `-Su` da por buena); `-S` una sola vez, al principio, y lo demás con `-u` sobre ese mismo índice; los paquetes nuevos que pida un arreglo, después de actualizar; y al final, los kernels viejos (sección 16). | Sin el paso 2, un arreglo "antes" nuevo no podría llegar a tiempo para destrabar la actualización que lo necesita. Void no reinicia servicios al actualizar librerías. |
| 50 | `pulso-mirrors` cambia `00-repository-main.conf` | **[error]** También hay que cambiar `nonfree`, `multilib` y `multilib-nonfree`. Y siempre **escribir copias en `/etc/xbps.d/`** con el mismo nombre de archivo, nunca editar `/usr/share/xbps.d/`, que xbps y los `void-repo-*` pisan al actualizar (rev. 2). Lista de espejos: la de `xmirror` (`/usr/share/xmirror/mirrors.lst`). | Un archivo de `/etc/xbps.d/` reemplaza al del mismo nombre en `/usr/share/xbps.d/`. |
| 51 | `pulso-cleaner`: `xbps-remove -Oo` | **[mejora]** `-O` (caché) sin preguntar; `-o` (huérfanos) solo **mostrando la lista y pidiendo confirmación**. Si alguien quita un metapaquete de escritorio, `-o` se lleva medio escritorio. | |
| 52 | `pulso-kernel`: arranque de prueba solo al cambiar de rama | **[corregido en rev. 2 y 3]** Para **toda** actualización de kernel, con `GRUB_DEFAULT=saved` y `60-pulso-kernel` (#38). **`grubenv` tiene que ser escribible:** GRUB no puede escribirlo sobre Btrfs, LUKS, LVM ni RAID. Regla: **ext4 por defecto**; con LUKS, `/boot` física en ext4 separada, obligatoria. **Versión 1** (rev. 3.1): solo ext4 y ext4 + LUKS, cada uno con su prueba; Btrfs, LVM y RAID no se ofrecen. Si una instalación no la tiene, el arranque de prueba automático se **desactiva** y se avisa. **Confirmación en dos niveles** (`pulso-kernel-confirm`): (1) arranque base (kernel, sistemas de archivos, servicios críticos); (2) gestor de inicio de sesión en marcha y, si corresponde, módulo NVIDIA cargado, sin esperar a que alguien entre a la sesión. Solo con los dos se fija el kernel nuevo. Sin escritorio, basta el nivel 1. Si no se confirma, el siguiente reinicio vuelve solo al kernel anterior (`grub-reboot` es de un solo uso). | Un servicio runit arranca antes que la parte gráfica: confirmar ahí daría por bueno un kernel con pantalla negra. |
| 53 | `pulso-users`: autologin LightDM/SDDM/GDM/greetd | Correcto. Lázaro ya lo hace (`lazaro-autologin`) para los tres primeros; greetd es nuevo. | |

### 1.7 Seguridad, compilación y CI (secciones 6 y 7)

| # | Especificación | Corrección | Justificación |
|---|---|---|---|
| 54 | Candado abierto en modo `"a"`; `PULSO_LOCK_HELD=1` | **[corregido en rev. 3]** Modo añadir, sí (corrección respecto a Lázaro: usar `8>>`, no `8>`). Pero **no `PULSO_LOCK_HELD`**: el proceso que tiene el candado **le pasa el descriptor abierto** al hijo (un `flock` sobre el mismo descriptor heredado no se bloquea). Además, `pulso-updater` detecta el candado **propio de xbps** (`/var/db/xbps/lock`: xbps espera y escribe "package database locked, waiting...") y lo muestra como "otro programa está instalando". | Una variable de entorno es una puerta para saltarse el candado, y además `pkexec` limpia el entorno: no llegaría. Comportamiento del candado de xbps leído en `lib/pkgdb.c`. |
| 55 | Bajar privilegios con `su -s /bin/sh usuario` | **[mejora]** `setpriv --reuid --regid --init-groups` con `env -i` y `HOME`, `USER`, `LOGNAME`, `PATH` puestos a mano, o un hijo con `os.setresuid` y entorno limpio. **Identidad real** (rev. 3): el UID sale solo de `PKEXEC_UID` (respaldo `SUDO_UID`/`DOAS_USER` únicamente si el proceso no vino de `pkexec`), y se valida que es numérico, distinto de 0 y que existe en `/etc/passwd`. | `setpriv` no limpia el entorno. |
| 56 | Firma con `xbps-rindex` | **[corregido en rev. 3.8]** Se firma **cada paquete** (`xbps-rindex --sign-pkg`). El índice **no lleva firma**: `--sign` solo escribe en él la clave pública y quién firma (probado); lo protege HTTPS. xbps corre siempre con la entrada cerrada, porque con una línea vacía acepta una clave desconocida. La clave pública `/var/db/xbps/keys/<huella>.plist` va en `pulso-base` y, además (rev. 2), **copiada dentro de la imagen live y en el sistema destino antes del primer `xbps-install`**. | Si no, xbps se detiene pidiendo confirmar la huella en la terminal en la primera instalación. |
| 57 | ISO con `void-mklive` en GitHub Actions | **[corregido en rev. 3.11]** La arma un guion propio, `iso/construir.sh` (sección 19). **[mejora]** Contenedor de Void en modo `--privileged`, con prueba de humo en la fase 0. **Firma separada** (rev. 3): la compilación y las pruebas corren sin claves; un trabajo aparte, en un *environment* protegido de GitHub y solo en `main` o etiquetas, **descarga los artefactos y solo firma y publica**, sin ejecutar código del repositorio compilado. Nunca `pull_request_target`. | Hoy Lázaro pasa `LAZARO_APK_KEY` al mismo trabajo que compila (limitado a `main`): mejor separarlo desde el principio en Pulso. |
| 58 | Edición Completa "con drivers propietarios" | **[aclaración]** `nvidia*`, `broadcom-wl-dkms` e `intel-ucode` sí se pueden redistribuir (están en `nonfree`, no son `restricted`). `hplip-plugin` y `b43-firmware` **no**. La Completa pesa más de 2 GB: no cabe en una *release* de GitHub; usar SourceForge, como Lázaro. | |
| 59 | (no estaba) | **[falta]** Regla equivalente a la de `CLAUDE.md` de Lázaro: todo cambio en la instalación que los equipos ya instalados también necesitan va con su arreglo en `pulso-fixes`, en el mismo PR, y una prueba lo comprueba. | En un sistema *rolling* es todavía más importante que en Alpine. |
| 60 | (no estaba) | **[decidido, rev. 2]** **Sin edición de 32 bits en la versión 1.** | Lázaro sobre Alpine ya cubre mejor los equipos de 32 bits; i686 en Void duplicaría la CI sin `multilib` ni NVIDIA moderna. |
| 61 | Portar `desktop-postinstall.sh` | **[corregido en rev. 2]** **No portarlo en bloque.** Gran parte de sus 7.166 líneas existe por carencias de Alpine (musl, BusyBox, OpenRC, paquetes `-lang`, fallos de LightDM/SDDM). La configuración de cada escritorio pasa a **archivos declarativos** dentro de los metapaquetes `pulso-desktop-*` y de `pulso-base` (`/etc/xdg/pulso`, `/etc/xdg/autostart`, archivos parciales en `/etc/`). Nada en `/etc/skel`, que no llega a las cuentas que ya existen (rev. 3.9). `pulso-postinstall` queda solo para lo que depende del equipo (gráfica, Optimus, idioma, teclado). | Lo que va en paquetes llega con las actualizaciones normales de xbps, sin necesitar un arreglo. Menos código y menos `pulso-fixes`. |
| 62 | Ligera "< 2 GB" con 5 escritorios sin internet | **[falta, rev. 2]** Medir el **presupuesto de tamaño** desde la fase 1, con un límite en la CI (falla si la Ligera pasa de 2 GiB). Usar el firmware por partes (`linux-firmware-network`, `-amd`, `-intel`, `-nvidia`) en vez del paquete completo `linux-firmware`. Si aun así no caben 5 escritorios, la Ligera lleva solo **XFCE + LXQt** sin internet y descarga los demás. | Qt6 (Calamares, LXQt, Quickshell), GTK 3/4, Mesa/LLVM y el firmware completo (unos 450 MB) superan con facilidad los 2 GiB del límite de GitHub. |
| 63 | Secure Boot (#26) | **[decidido, rev. 2]** Versión 1: **detección y guía visual** para apagarlo, en el manual y en el instalador. | Sin `shim` firmado por Microsoft, firmar con claves propias igual obliga a entrar al UEFI antes de arrancar la live. |
| 64 | Nombres de comandos | **[decidido, rev. 2]** **En inglés** (`pulso-updater`, `pulso-cleaner`...), como dice la especificación. Todo lo que ve la persona (menú, ventanas, manual) sigue en español, inglés y portugués con `.po`. | Coherente con `xbps-src` y las plantillas. |
| 65 | (no estaba) | **[falta, rev. 3] Archivos de Void que Calamares no escribe bien.** Calamares escribe al estilo systemd; Void lee otra cosa. `--post-copia` corrige: **locales** (Void usa `/etc/default/libc-locales` + `xbps-reconfigure -f glibc-locales`, no `/etc/locale.gen`); **teclado de la consola** (`KEYMAP` en `/etc/rc.conf`, no `vconsole.conf`); **reloj** (`HARDWARECLOCK` en `/etc/rc.conf`, `localtime` si hay Windows al lado); y comprobar que existe `/etc/machine-id` (módulo `machineid` de Calamares, con `dbus`), que `dbus` y `elogind` necesitan. | Si no, la consola de emergencia queda en teclado inglés y el reloj se corre una hora con Windows. |
| 66 | (no estaba) | **[falta, rev. 3] Red dentro del destino.** `--post-copia` copia `/etc/resolv.conf` de la live al destino mientras instala paquetes y lo devuelve a su estado al final (NetworkManager lo gestiona después). | Sin eso, `xbps-install` dentro del `chroot` no resuelve nombres. |
| 67 | (no estaba) | **[falta, rev. 3] Tiempo de compilación DKMS en el instalador.** La 470 tarda unos 5 minutos en compilarse en un equipo viejo (medido en Lázaro); `broadcom-wl` también compila. La barra de Calamares muestra el paso con su texto ("Preparando el controlador de la tarjeta gráfica, puede tardar varios minutos"), y el destino necesita `linux-lts-headers` y el compilador (unos 300 MB). | Sin aviso, cinco minutos quietos parecen un instalador colgado. |
| 68 | Broadcom en la Ligera | **[falta, rev. 3]** Un portátil con Wi-Fi Broadcom no tiene red con la Ligera, y no puede bajar el controlador. **Solución de Lázaro** (`paquetes/broadcom-wl`): un **módulo ya compilado** en la CI para el kernel exacto de la ISO (unos cientos de KB), que sirve en la live y en el sistema recién instalado (es el mismo kernel); el `broadcom-wl-dkms` se instala en la primera actualización, **en la misma transacción que `-Su`** (instalarlo antes sería una actualización parcial), y el precompilado se quita cuando el DKMS ya está compilado. Sin `conflicts` entre los dos: conviven y gana el DKMS (rev. 3.1, ver notas de la fase 0, 3.1). El precompilado se compila para los dos kernels de la ISO. Si aun así no hay red, el instalador lo dice **antes** de prometer instalación en línea y propone cable o el teléfono por USB. | Compilar DKMS en la live exigiría compilador y cabeceras en la ISO. |

---

## 2. Arquitectura corregida

### 2.1 Repositorios y paquetes

- **Repositorio `pulso-linux`** (vacío hoy): plantillas `xbps-src` en
  `srcpkgs/`, scripts de compilación de la ISO, pruebas y manual.
- **Repositorio de paquetes de Pulso** (firmado), con:
  - `pulso-base`: configuración del sistema (`xbps.d`, `sysctl.d`,
    `dracut.conf.d`, reglas `udev`, servicios runit propios, clave
    pública, ganchos del kernel).
  - `pulso-fixes`: los arreglos, paquete aparte `noarch` y sin dependencias (#49).
  - `pulso-tools`: motores en `sh` y ventanas GTK 3 (port de
    `lazaro-herramientas`).
  - `pulso-calamares`: Calamares 3.4.x desde Codeberg + módulo `pulsoextras`.
  - `pulso-desktop-plasma`, `pulso-desktop-xfce`, `pulso-desktop-lxqt`:
    metapaquetes de los tres escritorios con su configuración.
  - `nvidia470` de Pulso: mismos nombres de paquete que Void (con `-libs-32bit`) y los parches de Lázaro; el repositorio de Pulso va antes que los de Void en `/etc/xbps.d/` (ver #32).
  - `pulso-cloud`: port de `lazaro-nubes` (Python + rclone; casi directo).
- **Repositorios de Void activos de fábrica:** `main`, `nonfree`,
  `multilib`, `multilib-nonfree`.

### 2.2 Base del sistema instalado

| Pieza | Elección |
|---|---|
| Init y servicios | runit; servicios base del #22 |
| Sesión | `elogind` + `dbus` + `polkit` en los tres escritorios. Gestor de sesión: **LightDM** para XFCE y LXQt, **SDDM** para Plasma |
| Registros | `socklog-void` (rotación de `svlogd`, 10 × 1 MB) |
| Memoria | `zramen` (`zstd`, 50 % de la RAM) y `earlyoom`, con servicios propios de Pulso (rev. 3.8); `sysctl` y MGLRU por `/sys` del #17 |
| Initramfs | dracut, `hostonly` + `sloppy` + controladores de almacenamiento básicos + `zstd`, igual para todos los kernels |
| Tareas periódicas | `snooze -t` con marca de tiempo en servicios runit: TRIM semanal, limpieza de caché, aviso de actualizaciones, arreglos pendientes |
| Hora | `chronyd` |
| Audio | `pipewire` + `wireplumber` + `alsa-pipewire` + `libspa-bluetooth` + `rtkit`. `pulso-base` enlaza `10-wireplumber.conf` y `20-pipewire-pulse.conf` en `/etc/pipewire/pipewire.conf.d/` para que **un solo** arranque de `pipewire` (un `.desktop` en `/etc/xdg/autostart`, que leen los tres escritorios) levante toda la pila, y enlaza `50-pipewire.conf` y `99-pipewire-default.conf` en `/etc/alsa/conf.d/`. Tres `.desktop` en paralelo podrían arrancar en desorden. |
| Red | NetworkManager (+ `ModemManager` y PPPoE, como Lázaro) |
| Recorte | `noextract` del #14–#15: doc, help, info siempre; idiomas que no sean `en`, `es`, `pt` solo con disco < 32 GB |
| Arranque | GRUB con `GRUB_DEFAULT=saved`, ext4 o ext4 + LUKS en la versión 1 (con LUKS, `/boot` ext4 separada; si el particionado manual deja otro esquema, sin arranque de prueba); arranque de prueba para todo kernel nuevo, confirmado en dos niveles |

### 2.3 Instalación

```
ISO live (iso/construir.sh, SquashFS zstd, zram live, modo gráfico seguro)
   │
   ├─ Calamares (Qt) ───────┐
   └─ instalador de texto ──┴─► 1. particionar  2. copiar (unpackfs)
                                3. pulso-install --post-copia   (dentro del chroot del destino)
                                4. usuario  5. gestor de sesión (autologin)  6. GRUB
```

Orden dentro de `--post-copia` (rev. 3). Corre **dentro del `chroot` del
destino** (con `/proc`, `/sys`, `/dev` y `/run` montados por Calamares),
nunca sobre la live:

1. Clave de Pulso en `/var/db/xbps/keys/`, repositorios en `/etc/xbps.d/`
   (el de Pulso como `00-pulso.conf`)
   y `/etc/resolv.conf` de la live (#56, #66).
2. Quitar los restos de la live (#25b) y corregir los archivos de Void
   que Calamares escribe al estilo systemd (#65). Además (rev. 3.5):
   `rd.luks.uuid=` de cada línea de `/etc/crypttab` en
   `GRUB_CMDLINE_LINUX`, y `/etc/fstab` ordenado por punto de montaje
   (la etapa 1 de runit monta con `mount -a` en el orden del archivo).
3. Instalar `pulso-base` (dracut, `sysctl`, `udev`, PipeWire, ganchos).
4. `xbps-reconfigure -fa` **una sola vez**, aquí: deja el sistema
   copiado como uno recién instalado y genera el initramfs con la
   configuración de Pulso.
5. `pulso-hwprofile` (kernel principal y de respaldo, perfil,
   parámetros de arranque en `/etc/default/grub`).
6. `pulso-drivers` (firmware, microcódigo, NVIDIA, Broadcom; compila
   DKMS con aviso en la barra, #67).
7. `pulso-desktop-*` (la configuración viaja en ellos).
8. `pulso-postinstall` (solo lo que depende del equipo).
9. Rehacer **solo el initramfs de cada kernel instalado**, llamando a
   dracut directamente (no `xbps-reconfigure -f linuxX.Y`, que correría
   también `50-grub` y `60-pulso-kernel`; rev. 3.1), para que incluya o excluya
   `nouveau`/NVIDIA según el controlador elegido.
10. `pulso-fixes --marcar-todos`; devolver `/etc/resolv.conf`.

Después, Calamares crea el usuario (hereda `/etc/skel`, aunque se
prefiere `/etc/xdg/` para que las mejoras lleguen también a cuentas
existentes), configura el gestor de sesión (que ya está instalado) e
instala GRUB con `GRUB_DEFAULT=saved`, `preempt=full`, los parámetros de
NVIDIA y, si aplica, `ibt=off`. El instalador de texto sigue el mismo
orden. Durante la instalación, `60-pulso-kernel` **no** programa
arranques de prueba (detecta que está en modo instalación).

Ediciones:

- **Ligera** (< 2 GiB, GitHub, con límite comprobado en la CI): XFCE y
  LXQt sin internet, que son los de los equipos que más probablemente no
  tienen buena red; Plasma y Flathub, descargados. Firmware por partes.
  Si Plasma cabe en el presupuesto, se reconsidera con la medición de la
  fase 0.
- **Completa** (SourceForge): los tres escritorios, todo el firmware,
  NVIDIA 620/580/470, `broadcom-wl-dkms`, controladores de impresora
  libres, en un repositorio local firmado. Instala igual con o sin red.

---

## 3. Hoja de ruta corregida

Cambios de orden respecto a la especificación: la fase 1 termina con una
ISO **que instala** (no solo que arranca), porque todo lo demás se prueba
sobre ella; NVIDIA se divide entre fases por riesgo; los arreglos y el
actualizador entran pronto porque sin ellos el primer equipo instalado
queda sin camino de actualización.

### Fase 0. Prueba de viabilidad (1 a 2 semanas)

**Cerrada el 29-12-2026:** pasan 15 de las 16 pruebas ([cierre](fase-0/README.md#cierre-29-12-2026)).
La otra, el tamaño de la Ligera, se arregla en la fase 1 (#62).

Objetivo: confirmar las suposiciones que más cuestan si fallan.

1. `void-mklive` dentro de GitHub Actions (contenedor Void privilegiado)
   produce una ISO que arranca en QEMU, BIOS y UEFI.
2. Calamares 3.4.x compila con `xbps-src`, copia con `unpackfs` y llama
   a un `--post-copia` de prueba que limpia la live.
3. `pulso-nvidia470` (mismos nombres que Void, con los parches de Lázaro)
   compila con `linux-lts` y con `linux`, se instala **en lugar** del de
   Void sin choques (incluido `-libs-32bit`) gracias al orden de
   `/etc/xbps.d/`, y arranca en un CPU con IBT con `ibt=off`.
4. **ABI de Xorg:** el `nvidia470` y el `nvidia580` aceptan el
   `xorg-server` actual de Void (hoy `xserver-abi-video-25_1`, el máximo
   que admiten; se comprueba en cada actualización de Xorg).
5. `grub-reboot` y la vuelta atrás funcionan sobre ext4 y sobre ext4 +
   LUKS con `/boot` ext4 separada.
6. Primera medición del tamaño de la Ligera con XFCE + LXQt.
7. **GT 740 real** (rev. 3): `pulso-nvidia470` + `linux-lts` instalado
   desde la ISO de prueba, con la vuelta atrás al modo gráfico seguro.
8. Dentro del `chroot` del instalador: dracut `hostonly` detecta bien el
   equipo, los ganchos `10-dkms`/`20-initramfs`/`50-grub` se comportan
   antes de que GRUB esté instalado, y `xbps-query -o` encuentra (o no)
   los archivos que `noextract` no extrajo (#14).
9. **Plymouth en Void** (rev. 3.3, sección 11): con dracut y runit, el
   tema carga en QEMU (BIOS y UEFI), el pedido de contraseña de LUKS se
   ve y abre el disco, y Plymouth se cierra antes de LightDM sin dejar
   la pantalla en negro.

Entregable: un informe corto (pasa / no pasa) y el esqueleto del
repositorio `pulso-linux`.

### Fase 1. Base instalable

Qué va en cada PR, qué se comprobó, las pruebas (F1-1 a F1-16) y lo que
depende de Julián: [notas-fase-1.md](notas-fase-1.md).

1. Repositorio de paquetes firmado (`xbps-rindex --sign` y `--sign-pkg`)
   y publicación automática.
2. `pulso-base` con todo el 2.2 (configuración declarativa, PipeWire con
   enlaces, clave del repositorio).
3. `pulso-install --post-copia` + `pulso-calamares` (con `pulsoextras`)
   + instalador de texto, con la frontera del #25.
4. ISO Ligera con **un solo escritorio (XFCE)**, zram live, modo gráfico
   seguro y la pantalla de arranque de Pulso (Plymouth, sección 11).
5. `pulso-fixes` (port de `lazaro-arreglos`) con los momentos "antes" y
   "después" de actualizar (#49), su prueba, y la regla en `CLAUDE.md`.
6. Límite de tamaño de la Ligera en la CI (#62).
7. **`pulso-updater` mínimo** (rev. 3): buscar actualizaciones, la
   secuencia del #49, progreso, errores, `pulso-fixes` antes y después y
   aviso de reinicio. Sin ventanas de lujo: lo justo para que la primera
   ISO se pueda actualizar y reparar sin terminal.
8. Prueba de **actualización** en la CI (rev. 3): instalar con la ISO
   anterior publicada y actualizar al repositorio nuevo; mientras no haya
   ISO anterior, instalar y actualizar contra el repositorio del día.
9. Pruebas en QEMU: arranque live, instalación desatendida BIOS y UEFI,
   primer arranque, y comprobación de `zram`, `dracut`, `pipewire`,
   `socklog`, `chronyd`, `snooze` y del tema de Plymouth.
10. **Instalación en un equipo real** (rev. 3.7): el ASUS K53SV (Intel HD
    3000 + GT 540M, Fermi), con la primera ISO que instala. Es lo que QEMU
    no muestra: wifi, suspensión, batería, panel táctil y que dibuje la
    Intel.

### Fase 2. Hardware

1. `pulso-hwprofile` (port de `lazaro-recomendar` y de `lazaro-afinador --perfil`).
2. `pulso-drivers`: firmware, microcódigo, VA-API (#8), Broadcom, Realtek USB.
3. NVIDIA por ID PCI: `nvidia` (Turing+) y `nvidia580` (Maxwell–Volta),
   con Wayland, suspensión y Optimus con RTD3. En portátiles anteriores a
   Turing, el modo que apaga la NVIDIA (#35), probado en el K53SV.
4. Kepler: `pulso-nvidia470` con `linux-lts`, `ibt=off`, y la prueba de
   la CI que bloquea un salto de LTS que lo rompa. En la GT 740 real, ya
   instalada, ver también el OpenGL, que F0-14 no alcanzó a mostrar.
5. Gancho `60-pulso-kernel` + arranque de prueba de todo kernel nuevo
   (#38, #52).
6. Aviso de Secure Boot en la live y en el instalador; capítulo del manual.

### Fase 3. Herramientas centrales

`pulso-welcome`, `pulso-updater` completo (#49), `pulso-mirrors` (#50),
`pulso-cleaner` (#19, #51), `pulso-nvidia`, `pulso-kernel`,
`pulso-language` (#14), `pulso-tuning`. Todas con las reglas de la
sección 6 de la especificación (`pkexec`, `flock` en modo añadir con
descriptor heredado en vez de `PULSO_LOCK_HELD`, #54; sin `eval`).

### Fase 4. Resto de herramientas y escritorios

1. `pulso-printers` (con `hp-plugin` bajo demanda, #10), `pulso-shares`
   (`wsdd-native`, Samba seguro), `pulso-users`, `pulso-usb`,
   `pulso-backup`, `pulso-flathub`, `pulso-cloud`, `pulso-diag`.
2. LXQt (con LightDM, como XFCE) y Plasma (con SDDM, Wayland), cada uno
   con su metapaquete. Plasma se valida con `elogind` y runit en una
   gráfica Intel o AMD, en una NVIDIA con `nvidia` y en una con
   `nvidia580`.
3. ISO Completa con repositorio local.
4. Pruebas en hardware real: equipo viejo (HDD, 2 GB, Intel anterior a
   Broadwell), equipo moderno con RTX, portátil Optimus con RTD3 y
   portátil con Wi-Fi Broadcom (la GT 740 ya se probó en la fase 0 y el
   K53SV, en las fases 1 y 2).

---

## 4. Qué se reutiliza de Lázaro

| De Lázaro | En Pulso | Trabajo |
|---|---|---|
| `lazaro-usb`, `lazaro-respaldos`, `lazaro-nubes` | `pulso-usb`, `pulso-backup`, `pulso-cloud` | Casi directo: no dependen de la distribución |
| `lazaro-bienvenida`, `lazaro-usuarios`, `lazaro-red`, `lazaro-impresoras`, `lazaro-espacio`, `lazaro-espejo` | equivalentes `pulso-*` | Cambiar `apk`/OpenRC por `xbps`/runit; la interfaz queda |
| `lazaro-afinador`, `lazaro-recomendar` | `pulso-tuning`, `pulso-hwprofile` | Cambiar los ajustes del arranque (GRUB igual) y las rutas |
| `lazaro-instalar`, `lazaro-instalar-texto`, módulo `lazaroextras` | `pulso-install`, instalador de texto, `pulsoextras` | Reescribir la parte de paquetes; conservar el flujo |
| `lazaro-kernel` (arranque de prueba) | `pulso-kernel` | Quitar `linux-lazaro`; aplicar a todo kernel |
| `lazaro-nvidia`, `lazaro-nvidia-ventana`, `lazaro-graficas` | `pulso-nvidia`, `pulso-graphics` | Mucho más simple: sin sysroot |
| `lazaro-arreglos` + `arreglos/LEEME.md` | `pulso-fixes` | Directo |
| `texto.sh`, `idiomas/*.po`, `traducciones/extraer.py` | igual | Directo |
| `desktop-postinstall.sh` (alpine-desktop-setup) | archivos de `pulso-desktop-*` y `pulso-base`, y un `pulso-postinstall` pequeño | Se usa como lista de comprobación, no se porta en bloque (#61) |
| `repo/firma.sh`, `indexar.sh`, `verificar-publicado.py` | `pulso-repo` | Cambiar `abuild-sign` por `xbps-rindex` |
| `paquetes/nvidia-470` (parches) | `pulso-nvidia470` | Directo |
| Tema de Plymouth (`plymouth/generar-pulso.py`, `themes/lazaro`), `plymouth-salir`, `lazaro-prueba-plymouth` | tema `pulso`, cierre de Plymouth para runit, prueba en QEMU | Rehacer los cuadros con el isotipo oficial; agregar el pedido de contraseña de LUKS y el tamaño 2x; el cierre cambia de OpenRC a runit (sección 11) |
| Kernel Lázaro, sysroot Debian, `lazaro-actualizar-raiz`, `lazaro-traducciones` (extraer `-lang`) | — | **Se abandonan** |

---

## 5. Decisiones tomadas (17-12-2026)

1. **Sin edición de 32 bits** en la versión 1 (#60).
2. **Secure Boot:** detección y guía visual para apagarlo (#63).
3. **Comandos en inglés** (`pulso-*`); la interfaz, traducida (#64).

## 6. Fuentes

- Plantillas de `void-packages` (commit `b0e79af`, 17-12-2026):
  `nvidia`, `nvidia580`, `nvidia470`, `nvidia390`, `base-files` (vkpurge),
  `pipewire`, `zramen`, `dracut`, `hplip-plugin`, `b43-firmware`,
  `linux6.12` y `linux6.18` (configuración x86_64), `xorg-server`.
- Calamares: código del módulo `packages` (backend `xbps`) y lista de
  módulos (sin servicios runit); proyecto en
  [Codeberg](https://calamares.codeberg.page/).
- [Tom's Hardware: la 580 es la última rama para Maxwell, Pascal y Volta](https://www.tomshardware.com/pc-components/gpu-drivers/nvidia-to-axe-maxwell-pascal-and-volta-gpus-with-end-of-driver-support-580-series-drivers-will-be-the-last-to-support-gtx-900-and-1000-cards)
- [TechPowerUp: la 590 deja fuera a Maxwell y Pascal](https://www.techpowerup.com/343612/nvidia-deprecates-geforce-gtx-900-series-maxwell-and-gtx-10-series-pascal-with-linux-590-driver)
- [README de void-mklive](https://github.com/void-linux/void-mklive/blob/master/README.md.in)
- Lázaro Linux: `docs/nvidia/ARQUITECTURA.md` (secciones 3, 6 y 7),
  `live/usr/sbin/*`, `live/usr/share/lazaro/arreglos/LEEME.md`, `config.env`.

## 7. Revisión 2: cambios por las observaciones de Julián (17-12-2026)

| Tema | Antes (rev. 1) | Ahora | Puntos |
|---|---|---|---|
| Idiomas | `noextract` de todos los idiomas menos el elegido; cambiar de idioma con `xbps-install -f` | `en`, `es`, `pt` siempre; recorte solo con disco < 32 GB; un idioma nuevo exige antes `xbps-install -Su` | #14, 2.2 |
| Kepler | Fijar `linux6.12` y además mantener `nvidia470` parcheado | Solo `linux-lts` + `nvidia470` parcheado con los mismos nombres que Void (y `-libs-32bit`), repositorio de Pulso primero; CI que bloquea saltos de LTS; prueba de ABI de Xorg | #32, fase 0 |
| Instalador | Calamares delegaba "particionar, copiar, configurar" en `pulso-install`, y además usaba `packages` | Calamares y el instalador de texto particionan y copian; los dos llaman al mismo `pulso-install --post-copia`, que también limpia la live | #25, #25b, 2.3 |
| Initramfs | Genérico para el kernel de respaldo | Una sola configuración `hostonly` + `sloppy` + controladores de almacenamiento | #18 |
| Ganchos del kernel | "Después de DKMS" | `60-pulso-kernel`, después de `10-dkms`, `20-initramfs` y `50-grub` | #38 |
| GRUB | `GRUB_DEFAULT=saved` sin más | ext4 por defecto; `/boot` ext4 separada con Btrfs o cifrado | #52, 2.2 |
| Postinstalación | Portar las 7.166 líneas | Configuración declarativa en paquetes; `pulso-postinstall` pequeño | #48, #61 |
| Sesión | `seatd` opcional en Sway | `elogind` en todos los escritorios | #22, 2.2 |
| Tamaño de la Ligera | Sin control | Límite de 2 GiB en la CI desde la fase 1, firmware por partes, plan B XFCE + LXQt | #62 |
| PipeWire | `.desktop` por componente | Un solo `pipewire` con enlaces en `pipewire.conf.d` y `alsa/conf.d` | 2.2 |
| `setpriv` | Sin entorno | Con `env -i` y `HOME`/`USER` puestos | #55 |
| Clave del repositorio | Solo en `pulso-base` | También en la live y en el destino antes del primer `xbps-install` | #56 |
| Actualizador | `pulso-fixes` al final | Arreglos antes y después de `-Su` | #49 |
| Espejos | Cambiar archivos de repositorio | Siempre copias en `/etc/xbps.d/`, nunca `/usr/share/xbps.d/` | #50 |
| Decisiones | Pendientes | Tomadas | #60, #63, #64, sección 5 |

Comprobado en las plantillas de Void: los ganchos se llaman `10-dkms`
(`dkms`), **`20-initramfs`** (`dracut`; no `20-dracut`) y `50-grub`
(`grub`); los archivos de repositorio de fábrica viven en
`/usr/share/xbps.d/` (`xbps`).

## 8. Revisión 3: análisis de la revisión técnica consolidada (17-12-2026)

Veredicto por punto. **Aceptado**: entra tal cual. **Con cambios**: la
idea entra, con una corrección. **Corregido**: la premisa no era exacta.

| Punto de la revisión | Veredicto | Qué cambió en el plan |
|---|---|---|
| 1.1 Orden de Calamares y `--post-copia` | **Con cambios** | Orden nuevo en 2.3. Cambio: `xbps-reconfigure -fa` va **una vez, justo después de instalar `pulso-base`**, no al final; al final solo se rehace el initramfs de cada kernel. `-fa` al final volvería a configurar todos los paquetes (cachés de fuentes e iconos, locales, DKMS), minutos extra en un HDD, y el initramfs igual hay que rehacerlo después de elegir el controlador. |
| 1.2 `noextract` y `pulso-language` | **Aceptado + precisión** | #14. Precisión: el `!` niega la coincidencia **anterior** (`xbps.d(5)`), así que la excepción tiene que leerse después de la regla general. |
| 1.3 Actualizador mínimo en fase 1; `pulso-fixes` aparte | **Aceptado + precisión** | #49, fase 1. Precisión: `xcheckrestart` viene en `xtools-minimal` (ligero); `xtools` completo trae `git`, `curl` y `make`. |
| 1.4 `grubenv` en LVM/RAID; confirmación en dos niveles | **Aceptado** | #52. Agregado: la confirmación no espera a que alguien entre a la sesión, y sin escritorio basta el nivel 1. |
| 1.5 Candado sin variable; UID real | **Aceptado + motivo** | #54, #55. Motivo extra: `pkexec` limpia el entorno, así que la variable ni siquiera llegaría. El candado de xbps (`/var/db/xbps/lock`) espera en vez de fallar: el actualizador lo muestra. |
| 2.1 Revisión alta para `nvidia470` | **Corregido** | #32. La premisa no es exacta: por defecto xbps usa **el primer repositorio que tiene el paquete**, sin comparar versiones (`bestmatching=false`, `lib/rpool.c`). El orden ya basta; la revisión alta queda como segunda defensa por si alguien activa `bestmatching`. |
| 2.1 *Hold* de `linux-lts` en Kepler | **Aceptado** | #32. Solo en equipos con `nvidia470`, y se quita solo cuando llega el paquete compatible. |
| 2.1 Vuelta atrás según la tarjeta; `ibt=off` auditable; Fermi | **Aceptado** | #38, #31, #33. |
| 2.2 La gráfica manda sobre la RAM | **Aceptado + ampliado** | #40. Ampliado: con Kepler o modo seguro tampoco GNOME ni Plasma, porque los dos ya son solo Wayland. |
| 2.2 Broadcom en la Ligera | **Aceptado + solución** | #68: módulo precompilado para el kernel de la ISO, como ya hace Lázaro. |
| 2.3 `udevd`, `acpid`, `sv check`, un solo gestor de sesión | **Aceptado + precisión** | #22. Los servicios de Void ya traen `sv check dbus` (verificado en `NetworkManager`); solo hace falta en los propios de Pulso. |
| 2.3 `snooze -t` | **Aceptado** | #20. |
| 2.3 MGLRU por `/sys`, `dirty_bytes` proporcional | **Aceptado** | #17. |
| 3 Firma separada en la CI | **Aceptado** | #57. Lázaro hoy firma en el mismo trabajo que compila; Pulso lo separa desde el principio. |
| 3 GT 740 antes; pruebas de actualización | **Aceptado** | Fase 0 (punto 7) y fase 1 (punto 8). |
| 3 Inconsistencias editoriales | **Aceptado** | `pulso-cloud` en todo el plan; sección 0, punto 3, reescrito. |

### Agregados propios en esta revisión

| # | Qué | Por qué |
|---|---|---|
| 65 | Archivos de Void que Calamares escribe al estilo systemd: locales (`/etc/default/libc-locales`), `KEYMAP` y `HARDWARECLOCK` en `/etc/rc.conf`, `/etc/machine-id` | Sin esto la consola queda en teclado inglés y el reloj se descuadra con Windows. |
| 66 | `resolv.conf` dentro del `chroot` durante la instalación | Sin él, xbps no resuelve nombres en el destino. |
| 67 | Aviso en la barra durante la compilación DKMS; cabeceras y compilador en el destino | La 470 tarda unos 5 minutos en un equipo viejo. |
| 68 | Módulo Broadcom precompilado en la Ligera | Sin Wi-Fi no hay forma de bajar el controlador. |
| 2.3 | `60-pulso-kernel` no programa arranques de prueba durante la instalación | En el `chroot` no hay arranque que probar. |
| Fase 0 | Comprobar ganchos del kernel y dracut `hostonly` dentro del `chroot` | Son las dos cosas que más cambian entre "funciona en un sistema" y "funciona instalando". |

Fuentes nuevas de esta revisión: código de xbps (`lib/rpool.c`,
`lib/pkgdb.c`, `data/xbps.d.5`), plantillas `xtools` y `NetworkManager`
de `void-packages`, y sobre el fin de X11:
[GNOME quitó el backend X11 (heise)](https://heise.de/-11067046) y
[Plasma 6.8 será solo Wayland (The Register)](https://www.theregister.com/2025/11/28/kde_6_8_wayland_only/).

## 9. Revisión 3.1: notas de implementación de la fase 0 (17-12-2026)

Las condiciones concretas de la fase 0 y sus 15 pruebas están en
[notas-fase-0.md](notas-fase-0.md). Lo que cambió en este plan por ellas:

- Secuencia de Calamares sin `localecfg`, y `machineid` sin systemd. Con
  `systemd: true`, el módulo llama a `systemd-machine-id-setup`, que en
  Void no existe.
- `machine-id`: borrar antes de `dbus-uuidgen --ensure`, que conserva un
  identificador existente.
- Initramfs final con dracut directo (2.3, paso 9).
- Repositorio de Pulso como `00-pulso.conf`. xbps lee primero todo
  `/etc/xbps.d/` en orden alfabético y después `/usr/share/xbps.d/`
  (`lib/conf.c`).
- El candado lo toma el motor root: `pkexec` no deja pasar descriptores.
- Versión 1 solo con ext4 y ext4 + LUKS (#52).
- Broadcom sin `conflicts`, con el DKMS en la misma transacción (#68).
- Motivo corregido para no ofrecer GNOME en Kepler (#40).

## 10. Revisión 3.2: tres escritorios soportados (decisión de Julián, 17-12-2026)

| Escritorio | Para quién | Gestor de sesión | Sesión | En la Ligera |
|---|---|---|---|---|
| **Plasma** | ≥ 8 GB y gráfica con Wayland | SDDM | Wayland | se descarga |
| **XFCE** | 2 a < 8 GB, Kepler, modo gráfico seguro | LightDM | X11 | sin internet |
| **LXQt** | < 2 GB o procesador muy lento | LightDM | X11 | sin internet |

Lo que cambia en el plan:

- Fuera MATE, Sway, IceWM y GNOME. También Claudito Shell Fusion, que
  era la barra de Sway.
- Menos trabajo en la fase 4 (dos escritorios en vez de seis) y menos
  pruebas en la CI: 3 escritorios × BIOS/UEFI.
- **Dos gestores de sesión, no uno.** LightDM para XFCE y LXQt, porque
  su pantalla de entrada gasta menos memoria en equipos de 2 GB. SDDM
  para Plasma, por la sesión Wayland y el desbloqueo del llavero de KDE.
  `pulso-users` maneja el inicio automático de los dos; Lázaro ya lo
  hace con ambos (`lazaro-autologin`).
- LXQt y Plasma comparten Qt6 con Calamares. Eso ayuda en la Completa y
  en el sistema instalado. En la Ligera, Calamares ya lleva Qt6, así que
  LXQt suma poco.
- La pregunta "¿qué escritorio?" del instalador pasa a tener tres
  opciones, más "Sin escritorio" si se mantiene.

## 11. Revisión 3.3: pantalla de arranque con Plymouth (20-12-2026)

Plymouth no estaba en el plan. Lázaro lo usa (tema `lazaro`, con una
línea de pulso bajo el logo) y Julián mandó una animación base para el
de Pulso (GIF de 3 s, en `/mnt/project-files/pulso/marca/plymouth-base.gif`).

**Lo que da Void y lo que falta** (plantillas de `void-packages` en
`b0e79af` y `void-runit`):

- `plymouth` 22.02.122, de 2022, compilado sin integración con systemd.
  La plantilla solo agrega una regla de `udev`.
- **Nadie cierra Plymouth.** Ni el paquete ni `runit-void` (etapas 1, 2
  y 3 y sus `core-services`) lo mencionan. Pulso tiene que cerrarlo
  antes del gestor de sesión, como `plymouth-salir` de Lázaro: cerrar,
  volver a la consola del gestor con `chvt` y esperar `CanGraphical=yes`
  en el asiento. En runit no existe "antes de `lightdm`": **[corregido en
  rev. 3.10]** se cierra al final de la etapa 1, desde la consola 7 y sin
  `--retain-splash` (sección 18).
- **LUKS** (versión 1): con Plymouth en pie, dracut pide la contraseña a
  través de él (`plymouth ask-for-password`). Un tema `script` tiene que
  dibujar ese pedido (`Plymouth.SetDisplayPasswordFunction`); si no, la
  clave se escribe a ciegas. El tema de Lázaro no lo dibuja porque
  Lázaro no cifra discos.
- Sin Plymouth en la consola serie (`plymouth.ignore-serial-consoles`,
  como Lázaro). En el modo gráfico seguro se ve solo con UEFI: en BIOS el
  kernel no tiene dónde dibujarlo (rev. 3.10).
- Kepler: **[corregido en rev. 3.7]** `nvidia470` trae
  `nvidia-drm.modeset=1` de fábrica, pero la 470 no tiene `fbdev`: en el
  initramfs Plymouth usa el framebuffer del firmware o de GRUB. Falta
  ver en la GT 740 si aguanta el cambio cuando carga `nvidia-drm`
  (fase 2, cuando el instalador ponga el controlador).

**Diseño del tema `pulso`** (fase 1):

- **Guion:** el GIF de Julián. El pulso recorre la línea de izquierda a
  derecha, llega a la P, la P y el arco destellan y todo vuelve al
  reposo; se repite cada 3 s.
- **Dibujo:** con el isotipo oficial del kit
  (`logos/native_2k/pulso-symbol-standalone-2048x2048.png`, con
  transparencia), cuya propia línea de pulso atraviesa la P. El GIF no
  se usa tal cual: su P es un redibujo (otra forma, la línea separada de
  la letra y el degradado invertido) y la guía de marca prohíbe
  redibujar o recolorear el logo. Además es de 640×360, con 256 colores
  (bandas en los degradados), 10 cuadros por segundo y el fondo con
  ruido pegado a cada cuadro; sus 30 cuadros, recortados, pesan unos
  3,1 MiB en PNG dentro del initramfs, y el tema entero de Lázaro pesa
  1,1 MiB.
- **Cómo se pinta:** Plymouth pinta el fondo `#070B1A` liso a cualquier
  resolución. Encima van el logo fijo, los cuadros de la línea (solo la
  línea, transparentes) y un resplandor que se enciende con la
  opacidad, a 25 cuadros por segundo (rev. 3.10: con 50 se ve igual y un
  equipo viejo gasta casi el doble). El logo va en dos tamaños: normal y
  2x para pantallas de alta densidad. Presupuesto: 1,5 MiB como máximo.
- **Contraseña de LUKS:** un candado y puntos, sin texto que traducir.
  La clave se escribe con la distribución de teclado del initramfs: la
  prueba usa `la-latin1`.
- Los cuadros salen de un script del repositorio (como
  `plymouth/generar-pulso.py` de Lázaro). **[corregido en rev. 3.10]** Los
  PNG no se guardan en el repositorio: los dibuja la compilación del
  paquete `pulso-plymouth`, y la ISO lo instala ya hecho.

## 12. Revisión 3.4: resultados de la primera parte de la fase 0 (20-12-2026)

Detalle y evidencia en [fase-0/informe.md](fase-0/informe.md). Pasan
F0-1, F0-2 (primera parte), F0-8, F0-9, F0-10 y F0-13; no pasa F0-15.
Lo que cambia en el plan:

- **#31, Kepler:** el blob de la 470 no cumple IBT con ningún kernel
  (con 6.12 objtool da 31.197 avisos de `ENDBR`; con 6.18 y 7.3 no avisa
  porque el parche 20 de Lázaro apaga objtool en el blob). La regla de
  `ibt=off` se mantiene tal cual, para todos los kernels, y el manual
  avisa que el controlador queda fuera de la mitigación de Retbleed.
- **#31, Kepler:** el `nvidia470` de Void no compila con 6.18 ni con 7.3;
  el de Pulso sí, con los tres kernels de Void. Se confirma el paquete
  propio.
- **#62, tamaño de la Ligera:** la ISO de prueba pesa 2.398 MiB. Se
  proponen tres recortes sin costo (initrd de la live sin red ni
  nouveau, 140 MiB; firmware de servidores con `noextract`, unos 180;
  visor de PDF sin WebKit, unos 80) y LibreOffice fuera de la Ligera,
  como en Lázaro (queda en unos 1.560 MiB). Con LibreOffice dentro, sin
  Java ni kernel de respaldo, quedaría en unos 1.830. **Decisión de
  Julián (20-12-2026): LibreOffice fuera de la Ligera**; si se marca en
  el instalador, se descarga con internet, como en Lázaro. La Completa
  lo trae.
- **Fase 1, ISO:** el initrd de la live lleva su propia configuración de
  dracut (sin los módulos de red y sin nouveau, que carga después desde
  la raíz); se vuelve a medir con Plymouth (F0-16), que quiere el
  controlador de video en el initrd.
- **Fase 1, CI:** una tarea adelanta `VOID_PACKAGES_REV` cuando el
  repositorio binario de Void ya compiló esa revisión.
- **Notas 1.1:** `bluetooth` no existe en Void sin `bluez`; `users.conf`
  no puede exigirlo.

## 13. Revisión 3.5: resultados de la segunda parte de la fase 0 (20-12-2026)

Detalle y evidencia en
[fase-0/informe-segunda-parte.md](fase-0/informe-segunda-parte.md).
Pasan F0-2, F0-3, F0-4, F0-5, F0-6, F0-7, F0-11, F0-12 y F0-16 (este,
con un aviso). Lo que cambia en el plan:

- **2.3, `--post-copia`, paso 2:** pone `rd.luks.uuid=` de cada línea
  de `/etc/crypttab` en `GRUB_CMDLINE_LINUX`. dracut dentro del `chroot`
  no lo mete en el initramfs y, sin systemd, el módulo `crypt` no pide la
  clave sin él.
- **2.3, `--post-copia`, paso 2:** ordena `/etc/fstab` por punto de
  montaje. Calamares lo escribe en el orden del disco (`/boot/efi`,
  `/boot`, `/`) y la etapa 1 de runit monta con `mount -a` en el orden
  del archivo: con `/boot` aparte (LUKS), `/boot/efi` no existe todavía,
  `mount -a` falla y el equipo queda en una consola de emergencia tapada
  por Plymouth. systemd ordena los montajes por su cuenta; runit no.
- **#22, servicios:** `elogind` y `polkitd` sin servicio de runit; los
  arranca D-Bus cuando alguien los pide, como en Void por defecto. Con
  los dos caminos, cuando LightDM los pide antes de que runit los
  levante, D-Bus lanza una copia y la de runit queda reintentando cada
  segundo para siempre.
- **Sección 11 y notas 2.5, cierre de Plymouth:** al final de la etapa 1
  de runit, con un archivo en `/etc/runit/core-services/`. Cerrarlo desde
  LightDM deja menos negro (0,4 s contra 1 s) pero en BIOS con 6.12 asomó
  la consola de texto. **[corregido en rev. 3.10]** Sin `--retain-splash`,
  que fue lo que se usó aquí.
- **Fase 1, tema `pulso`:** con el kernel 6.12, Plymouth 22.02 pinta su
  fondo solo detrás de los dibujos. El tema tiene que repintar todo el
  fondo; si no alcanza, Plymouth más nuevo en el repositorio de Pulso.
  El tema de prueba con el isotipo (la vista previa aprobada) pesa
  1,6 MB y usa unos 30 MiB más de memoria que uno sin cuadros: la fase 1
  baja los cuadros de la luz. **[hecho en rev. 3.10]** Alcanzó con el
  tema, sin un Plymouth más nuevo (sección 18).
- **Notas 1.1, Calamares:** `localeGenPath: /etc/default/libc-locales`,
  `guessLayout: false`, `entropy-files: []`, la secuencia termina en la
  pantalla `finished` con `restartNowCommand` sin `systemctl`, y
  `bluetooth` con `must_exist: false`.
- **Fase 1, `pulso-calamares`:** parche para los botones en inglés de la
  primera pantalla.

## 14. Revisión 3.6: la GT 740 real y la ISO que envejece (23-12-2026)

- **La live en la GT 740 (F0-14):** con nouveau y el kernel
  6.18, la pantalla queda en negro (GK107, BIOS, HDMI). No se sabe por
  qué. `iso/gt740/` es una ISO aparte con `linux-lts` y `nvidia470` para
  probar el controlador y sacar el registro de nouveau.
- **Modo seguro en BIOS:** sin controlador de video no hay `/dev/dri` ni
  `/dev/fb0`, elogind no marca `seat0` como gráfico y LightDM espera para
  siempre sin arrancar Xorg. El modo seguro necesita
  `logind-check-graphical=false` y el controlador `vesa` (llega a XFCE en
  QEMU). `nomodeset` no sirve en la live: `void-mklive` apaga LightDM.
- **2.3, `--post-copia`, paso 6 (DKMS):** Void solo guarda la última
  versión de cada paquete. Si el espejo saca un kernel nuevo después de
  armada la ISO, sus encabezados no sirven para el kernel de la live y
  DKMS falla (corrida 51463425261: 6.18.70 en la ISO, 6.18.71 en el
  espejo). Antes de bajar encabezados hay que poner los kernels en la
  versión del espejo y quitar los de la live. `vkpurge` no los quita: en
  una instalación de verdad son el kernel que está corriendo. Para una
  ISO de meses esto pasa **siempre**, y en Kepler deja el equipo sin
  video.
- **Notas 3.1, `xbps-install -Su paquete…`:** con nombres, xbps actualiza
  solo esos paquetes, no el sistema, y corta si alguno no está instalado
  (`bin/xbps-install/main.c`). El actualizador no puede agregar un DKMS
  nuevo en la misma orden que `-Su`; el orden se decide en la fase 1.

## 15. Revisión 3.7: el 470 exige `modeset=1` desde Linux 6.12 (29-12-2026)

Julián probó `iso/gt740/` en el equipo real: la entrada NVIDIA quedó en
negro desde Ventoy normal y en XFCE a 640x480 desde Ventoy en modo
grub2; la de VESA llegó a XFCE. Con `nvidia-drm.modeset=1` escrito a
mano en el menú, NVIDIA dibujó a 2560x1440, como con Lázaro.

**Cierre de F0-14:** la ISO corregida (corrida
[52631417848](https://github.com/Entropio1984/pulso-linux/actions/runs/52631417848))
arrancó en ese equipo sin agregar nada y NVIDIA dibujó a 2560x1440 y
59,95 Hz, sin errores suyos en Xorg ni en el kernel. Nadie confirmó la
imagen, y a los 2 minutos volvió sola a XFCE con `vesa`.

- **Causa** (leída en el código y confirmada en el equipo): el parche
  del 470 para Linux 6.12 cambió la forma de avisar las conexiones de
  pantallas y ahora depende de `nvidia-drm.modeset=1`. Con el `0` de
  fábrica, `nvidia-drm` registra la tarjeta y la quita enseguida
  (`Failed to initialize the nv-hotplug-helper DRM client`). Sin ella no
  aplica `10-nvidia-drm-outputclass.conf` y Xorg, por su cuenta, nunca
  prueba `nvidia`. Sin framebuffer falla en bucle (negro); con el que
  deja GRUB usa `fbdev`.
- **Cambio 32:** entra el parche 21 de Lázaro (`modeset=1` de fábrica),
  `revision=101`. Lo habíamos dejado fuera a la espera de esta prueba.
  F0-9 comprueba el valor en cada kernel. Lázaro no lo sufre porque no
  compila `nvidia-drm`. El `nvidia470` de Void tiene el mismo problema.
- **Cambio 38, el vigilante:** `iso/gt740/` ensaya la vuelta atrás. Lo
  que el definitivo tiene que cumplir:
  - Que aparezca el escritorio no prueba nada: Xorg puede dibujar con
    `fbdev`. Hay que mirar quién dibuja.
  - NVIDIA puede dibujar y el monitor no mostrar nada: la primera vez, la
    persona confirma la imagen; si no, vuelve solo.
  - Para volver hay que detener el gestor de sesión y quitar los módulos
    de NVIDIA antes de arrancar `vesa`, que no toma una tarjeta con
    controlador. Y bloquearlos: la biblioteca EGL de NVIDIA los carga
    otra vez con `nvidia-modprobe` en cuanto un programa la usa.
  - El motivo queda a la vista, en pantalla, no solo en un registro.
  - La pregunta sale primero y el resto se llena después. El informe de la
    ISO esperaba a `glxinfo`, que en este equipo tardó varios segundos,
    con la cuenta atrás ya corriendo: dos de las tres fotos lo muestran a
    medias.
- **Cambio 28, el modo seguro en BIOS:** con `gfxpayload=auto`, GRUB
  pregunta la resolución por la BIOS de la tarjeta; la GT 740 no contesta
  por HDMI y queda en 640x480. Va una lista fija (`1280x1024x32`,
  `1024x768x32`, `auto`), como la que arma Lázaro. 1280x1024 es lo máximo
  que ofrece esa BIOS, así que el modo seguro llega hasta ahí. Sin
  framebuffer, `vesa` necesita además los rangos del monitor escritos a
  mano.

## 16. Revisión 3.8: notas de la fase 1 (29-12-2026)

Las condiciones y las pruebas de la fase 1 están en
[notas-fase-1.md](notas-fase-1.md); su sección 10 compara lo de antes y
lo de ahora. Salió de compilar xbps 0.60.7 y correrlo con repositorios de
prueba, y de leer `void-mklive`, `void-runit` y el módulo `partition` de
Calamares.

- **#56, firma:** `xbps-rindex --sign` no firma el índice, solo le pone la
  clave pública. Lo firmado es cada paquete.
- **#49, actualizador:** xbps termina en 0 sin internet, y también cuando
  una actualización anterior se cortó y dejó paquetes sin configurar. El
  actualizador tiene que darse cuenta de las dos cosas por su cuenta.
- **Sección 14, paquetes nuevos:** los que pida un arreglo se instalan
  después de `-Su`, con el sistema ya entero y antes de reiniciar.
- **Archivos de otros paquetes:** xbps solo ve el choque cuando los dos
  paquetes van en la misma transacción. Pulso no pone archivos de otro
  paquete, y la CI lo revisa.
- **#25b, restos de la live:** lo que solo sirve en la live va en un
  paquete `pulso-live`, que `--post-copia` quita con una orden.
- **#28, modo gráfico seguro:** lo elige sola una Kepler y lo hereda el
  sistema instalado.
- **Particiones:** `/boot` aparte solo con cifrado necesita un parche
  corto en Calamares. La pantalla de particiones real todavía no se
  probó: en la fase 0 el particionado era simulado.
- **#52, `saved_entry`:** la primera entrada del menú hasta que la fase 2
  traiga `60-pulso-kernel`.
- **#19, kernels viejos:** lo mínimo pasa a la fase 1, porque un `/boot`
  de 1 GiB se llena antes.
- **Recomendaciones de Julián** a esas notas, el mismo día: aplicadas
  (sección 11 de las notas). Las que cambian el plan: un repositorio por
  Release, el índice se reemplaza sin borrarlo antes, el actualizador usa
  un solo índice en toda la corrida, la elección de la gráfica,
  `cryptsetup` y `os-prober` van en `pulso-base` para no irse con la
  live, y LUKS2 se crea con un límite de 512 MiB para el cálculo de la
  clave.

## 17. Revisión 3.9: lo que cambió al escribir `pulso-base` y XFCE (30-12-2026)

El detalle está en las secciones 3 y 4 de
[notas-fase-1.md](notas-fase-1.md).

- **#28, modo gráfico seguro en UEFI:** dibuja Xorg con `fbdev`, en la
  pantalla que dejó el firmware. El kernel de Void trae `simpledrm`, pero
  no le entrega esa pantalla.
- **#28, quién lo elige solo:** además de una Kepler, cualquier gráfica
  para la que el kernel no traiga controlador. En ese modo el equipo no
  se suspende, porque la pantalla no volvería.
- **#17:** las páginas gigantes no se tocan; el kernel de Void ya las trae
  como queríamos.
- **#61:** los ajustes del escritorio van en `/etc/xdg/pulso`. Así las
  mejoras llegan también a las cuentas que ya existen, menos los atajos
  de teclado.
- **Sesiones:** al cerrar la sesión se cierran todos sus programas. El
  motor del actualizador (#49) sale antes de ese grupo, para que cerrar
  la sesión no deje una actualización a la mitad.
- **Aspecto:** dos paquetes propios, `pulso-artwork` y
  `pulso-icon-theme`. El tema se genera del que ya traen GTK 3 y GTK 4,
  con los colores de la marca.

## 18. Revisión 3.10: la pantalla de arranque y qué se ve si algo falla (30-12-2026)

El detalle está en la sección 4 de
[notas-fase-1.md](notas-fase-1.md).

- **Sección 11, el tema:** queda en un paquete, `pulso-plymouth`, con la
  animación aprobada. Pesa 1,4 MiB y usa 20 MiB de memoria donde el de la
  fase 0 usaba 28. El fondo queda entero con 6.12 y 6.18, con el Plymouth
  de Void.
- **Secciones 11 y 13, el cierre:** sin `--retain-splash`. Con esa opción
  la imagen no quedaba en pantalla, y si LightDM fallaba la consola de
  texto no se volvía a ver. Ahora se cierra desde la consola 7, pintada
  del color de la marca, y de ahí sale la pantalla de inicio.
- **#28, modo gráfico seguro:** se pone solo, a los 20 segundos, si el
  kernel tiene un controlador para la gráfica pero ninguno respondió.
- **Si el escritorio no llega en un minuto,** la consola dice qué pasa y
  qué hacer, en el idioma del sistema. Lo mismo si un disco no se puede
  montar o no aparece: antes, esa consola quedaba detrás de la animación.
- **Fase 1, instalador:** el menú del sistema instalado lleva una entrada
  "modo gráfico seguro", porque ese aviso manda a elegirla.

## 19. Revisión 3.11: la ISO Ligera (30-12-2026)

El detalle está en la sección 4 de
[notas-fase-1.md](notas-fase-1.md).

- **#57, cómo se hace:** con un guion propio y no con `void-mklive`. Con
  él, el usuario de la live, sus permisos y su inicio automático quedaban
  en la imagen que después se copia al disco, y había que borrarlos uno
  por uno (#25b). Ahora se escriben en la memoria en cada arranque: en lo
  que se copia nunca existieron.
- **El menú** es GRUB en BIOS y en UEFI, el mismo del equipo instalado. En
  tres idiomas, con dos ayudas nuevas: comprobar si la memoria USB quedó
  bien grabada, y probar la RAM.
- **Copiar a la memoria** muestra cuánto falta y avisa cuándo se puede
  sacar la memoria USB. Si la RAM no alcanza, sigue desde la memoria USB.
- **UEFI de 32 bits:** la ISO también arranca ahí. Son equipos de 64 bits
  de 2012 a 2015 con el firmware de 32.
- **#62, tamaño:** la primera armada con Void de verdad pesa 1.429 MiB,
  casi mil menos que la de la fase 0. El visor de PDF es Evince, el más
  liviano de los que no traen WebKit (9 MiB).
- **Sin dónde dibujar la animación** (una BIOS sin controlador de video,
  como la GT 740), la consola avisa que Pulso está arrancando y, con el
  disco cifrado, dónde escribir la clave. Antes quedaba en negro.
- **Pruebas:** la CI arranca la misma ISO que se publica, sin agregarle
  nada, como DVD, como memoria USB y desde Ventoy.
