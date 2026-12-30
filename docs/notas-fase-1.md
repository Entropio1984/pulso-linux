# Notas de implementación para la fase 1 de Pulso Linux

Acompañan a [plan-pulso-linux.md](plan-pulso-linux.md) (revisión 3.11).
Dicen qué va en cada parte de la fase 1, qué se comprobó antes de
escribir código, qué falta comprobar y con qué prueba se da por buena.

- **Fecha:** 29-12-2026. Revisadas por Julián el mismo día: sus
  recomendaciones y qué se hizo con cada una están en la sección 11.
  Las secciones 3 y 4 están al día con lo que se aprendió al escribir las
  partes 2 y 3 (30-12-2026).
- **Origen:** la lista de la fase 1 del plan (sección 3) y lo que la
  fase 0 dejó pendiente.
- **Verificado contra:** el código de xbps 0.60.7 (`b834536`),
  `void-mklive` (`92e580a`), `void-packages` (`b0e79af`), `void-runit`
  (`8a77597`), el módulo `partition` de Calamares (3.3.15), `kpmcore`
  (26.08.3) y Lázaro (`1bfea55`). xbps además se compiló y se corrió con
  repositorios de prueba y un servidor que redirige como GitHub.
- **Marcas:** ✅ probado (con xbps, o en la fase 0) · 📖 leído en el
  código, falta probarlo · 🔎 no se sabe todavía: es lo primero que hace
  esa parte · ✏️ cambia lo que decía el plan (resumen en la sección 10).

---

## 0. Resumen

Al terminar la fase 1 hay una **ISO Ligera con XFCE que se instala sin
internet, se actualiza sin terminal y se repara sola** con
`pulso-fixes`. Son seis partes, cada una en su PR:

| Parte | Qué entrega | Necesita |
|---|---|---|
| 1. Repositorio firmado | La CI compila, prueba, firma y publica los paquetes | la clave de Julián, solo para publicar |
| 2. `pulso-base` y XFCE | La configuración del sistema y del escritorio, en paquetes | parte 1 |
| 3. ISO Ligera | La live con la marca, el modo gráfico seguro y menos de 2 GiB | parte 2 |
| 4. Instalador | Calamares y `pulso-install --post-copia` de verdad | parte 3 |
| 5. Arreglos y actualizador | `pulso-fixes`, `pulso-updater` mínimo y su prueba | parte 4 |
| 6. Instalador de texto | La salida para cuando el escritorio no abre | parte 4 |

Después salen la **versión 0.1** y la prueba en el ASUS K53SV. Es el
primer momento en que hace falta un equipo real: hasta ahí todo se prueba
en QEMU.

---

## 1. Lo que depende de Julián

| Qué | Cuándo | Mientras tanto |
|---|---|---|
| **Crear la clave que firma los paquetes** y guardarla en GitHub, con una copia fuera de internet. La parte 1 trae un script que la crea y los pasos. La clave privada no pasa por el chat ni por el repositorio. | Antes de la primera publicación | La CI firma con una clave de un solo uso: ninguna parte se frena |
| **Decir si se puede borrar el disco del K53SV**, o si hay que instalar al lado de lo que tiene. | Antes de la prueba | La guía de esa prueba empieza por la live, que no toca el disco |
| **Aprobar el aspecto:** Plymouth definitivo, fondo, pantalla de inicio y pantallas del instalador, con capturas. | Partes 3 y 4 | Se sigue con lo aprobado en la fase 0 |
| **Sacar la versión 0.1** desde Actions, como en Lázaro. | Al final | |
| **Probar en el K53SV** con una guía corta. | Con la 0.1 | |

Decisiones ya tomadas en estas notas, que se pueden cambiar en la
revisión:

| Decisión | Por qué |
|---|---|
| Los paquetes se publican en una Release fija (`repo`) de `pulso-linux` | Es lo que ya hace Lázaro; no cuesta nada y no tiene límite de descargas |
| Las mejoras llegan a los equipos **solo con versiones numeradas**. Excepción: lo que Void obliga a recompilar (`nvidia470` con un kernel o un Xorg nuevo) | La misma regla que Julián puso en Lázaro (16-11-2026) |
| Cada publicación espera la aprobación de Julián en GitHub | Nadie más, ni la CI, puede firmar por su cuenta |
| La instalación no actualiza: deja el sistema como la ISO y el actualizador lo pone al día al primer inicio | Instala igual con y sin internet, y tarda lo mismo |
| Los equipos bajan de Void por el espejo mundial (Fastly) | Es el que usó la CI en toda la fase 0; `pulso-mirrors` lo podrá cambiar |

---

## 2. Parte 1: repositorio firmado

### Qué entra

- **Compilar solo lo nuevo.** La CI compila las plantillas de `srcpkgs/`
  cuya versión no está publicada. Las demás se bajan ya compiladas.
- **Firmar con una clave de un solo uso** en los PR: todas las pruebas
  corren sin la clave de verdad.
- **Publicar en un trabajo aparte** (#57), dentro de un *environment*
  protegido: no compila nada, comprueba que la clave privada es la pareja
  de la pública del repositorio, firma en un contenedor sin red, sube los
  paquetes y, al final, el índice. Otro trabajo, sin claves, instala todo
  desde la dirección real en un Void limpio.
- ✏️ **El índice se cambia sin borrarlo antes.** El nuevo se sube con otro
  nombre; después el viejo pasa a llamarse `x86_64-repodata.anterior` y
  el nuevo toma su lugar. Son dos cambios de nombre, sin ninguna subida
  en el medio, y si algo falla vuelve el anterior. Desde la segunda
  publicación ya hay un `.anterior` más viejo: se borra justo antes del
  primer cambio, porque GitHub no acepta dos archivos con el mismo
  nombre.
- ✏️ **Se publica sin fiarse de la dirección pública,** que en GitHub va
  unos minutos atrasada (abajo, "Comprobado"). Lo publicado se lee por la
  API. Cada índice nuevo lleva anotado de cuál salió, y no se pone si el
  que está es otro. Después de cada cambio se espera, hasta 15 minutos, a
  que se vea; si no se ve, vuelve el anterior.
- ✏️ **Volver atrás sube otra vez el índice anterior,** en vez de
  cambiarle el nombre, para que tenga la fecha de ese día.
- ✏️ **Un repositorio por Release.** Una Release es una sola carpeta, y
  xbps llama siempre `x86_64-repodata` al índice. En `repo` van todos los
  paquetes de Pulso, también los `-32bit` y los de NVIDIA. Lo que no
  pueda convivir ahí, como el futuro `performance`, va en otra Release.
- **Una versión publicada no se toca.** Si cambia una plantilla y no su
  `revision`, la CI falla.
- **Limpieza:** se guardan las tres últimas versiones de cada paquete.
- **Seguir a Void:** los lunes la CI compila todo con el `void-packages`
  de hace tres días, que Void ya alcanzó a compilar. Si pasa, dice qué
  revisión se puede poner en `VOID_PACKAGES_REV` (plan, sección 12).
  Además instala lo publicado en el Void de ese día.

### Comprobado

- ✏️ ✅ **El índice no lleva firma.** `xbps-rindex --sign` solo escribe en
  él la clave pública y quién firma. Lo firmado es cada paquete (`.sig2`).
  Quien controlara el servidor podría mostrar una lista vieja, pero no
  colar un paquete: con uno cambiado, xbps se negó y lo borró. La lista
  la protege HTTPS. Corrige el #56.
- ✏️ ✅ **Una clave desconocida se acepta con Enter.** Con `-y` y sin
  entrada, xbps se niega; con una línea vacía, la importa. Los motores de
  Pulso llaman a xbps siempre con la entrada cerrada, y la clave va
  puesta de antemano.
- ✅ El archivo de la clave (`/var/db/xbps/keys/<huella>.plist`) sale de
  la clave pública con un script corto: la huella es la misma que calcula
  xbps. La de Pulso está en el repositorio desde el 30-12-2026 y va
  puesta en `pulso-base`; F1-1 revisa que sea esa y ninguna otra.
- ✅ xbps sigue las redirecciones de GitHub y retoma una descarga
  cortada.
- ✅ **Si el índice falta un momento, nada se rompe:** el equipo sigue con
  el que ya tenía y actualiza lo demás.
- ✅ **Los paquetes `-32bit`** son `x86_64` para xbps y tienen nombre
  propio: se instalan desde el mismo índice que el resto. Solo sus
  dependencias (glibc y X de 32 bits) piden el multilib de Void.
- ✅ **`xbps-rindex -a` no avisa** si un paquete cambió sin subir su
  versión: lo salta y termina bien. Lo tiene que ver la CI.
- ✅ **Tampoco avisa si aparta un paquete.** Cuando cambia una biblioteca
  y otro paquete del índice todavía usa la vieja, los deja a un lado
  (`Staged`), no le llegan a nadie y termina bien. Lo mismo hace con una
  versión menor que la publicada. `repo/indice.sh` mira los tres casos y
  corta.
- ✅ **La revisión fijada de `void-packages` envejece en días.** `xbps-src`
  usa el paquete compilado de Void solo si tiene la misma versión que la
  plantilla (en la fase 0 anotamos que alcanzaba con una mayor, y no es
  así), y corta si una biblioteca cambió de número. Las dos cosas
  pasaron con kpmcore. Ahora `ci/void-al-dia.sh` pone las versiones y las
  bibliotecas que Void publica ese día antes de compilar, y si aun así
  falta algo, `xbps-src` falla sin compilarlo.
- ✅ **`xbps-rindex -c` borra del índice** lo que no esté en la carpeta:
  no se usa al publicar por partes.
- ✏️ ✅ **La dirección pública de una Release va atrasada.** GitHub guarda
  cada respuesta por un tiempo, también los "no existe", y no todos los
  pedidos llegan al mismo servidor: un índice recién subido siguió dando
  404 casi dos minutos en unos pedidos, cuando otros ya lo veían. A los
  equipos no les afecta: ven el índice anterior, y sus paquetes siguen
  ahí. A la publicación sí. En la primera prueba real, la segunda
  publicación leyó que no había nada publicado y armó un índice con un
  paquete de los nueve.
- ✅ **El índice no falta durante el cambio.** En esa misma prueba, dos
  publicaciones con un pedido cada 0,2 s: ninguno de los 304 se quedó sin
  índice.
- ✅ **xbps le dice al servidor de cuándo es el índice que ya tiene,** y
  un servidor le contesta que no hay nada nuevo si el suyo es más viejo.
  Con GitHub no pasa, porque xbps 0.60.7 no repite la fecha después de una
  redirección. En un espejo sin redirección, un equipo se quedó con el
  índice retirado.
- 📖 En un repositorio público son gratis los
  [*environments* con aprobación](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments),
  y un trabajo no ve sus secretos hasta que se aprueba. Una
  [Release](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases)
  admite 1.000 archivos de hasta 2 GiB, sin límite de descargas.

### Falta comprobar

- 🔎 El flujo "Publicar paquetes" completo, con la aprobación. GitHub solo
  deja correrlo cuando ya está en `main`, y necesita la clave. Sus
  programas son los mismos que prueba la CI.

---

## 3. Parte 2: `pulso-base` y el escritorio XFCE

### Qué entra en `pulso-base`

| Pieza | Cómo | Estado |
|---|---|---|
| Nombre del sistema (`/usr/lib/os-release`, `/etc/issue`) | El archivo es de `base-files`. `pulso-base` lo escribe al instalarse, y un `noextract` evita que una actualización lo pise y que `xbps-pkgdb -a` se queje de él. `ID=pulso`, `ID_LIKE=void` | ✏️ ✅ |
| Repositorios y clave | `00-pulso.conf`, la clave, y los cuatro repositorios de Void | ✅ |
| Recorte | `10-pulso-trim.conf`: ayuda, manuales, firmware de servidores (#14, #15) | ✅ |
| Memoria | Servicios propios `pulso-zram` (`zstd`, 50 %, sin pasar de 4 GiB) y `pulso-earlyoom`, que usan los programas de Void. Sus ajustes van en `/etc/pulso/memoria.conf` | ✏️ ✅ |
| Kernel | `sysctl` en `/usr/lib/sysctl.d/`; lo que no es `sysctl` (MGLRU, `dirty_bytes` según la RAM) en la etapa 1 de runit. Las páginas gigantes no se tocan: el kernel de Void ya las trae en `madvise` | ✏️ ✅ |
| Tareas | `pulso-trim` y `pulso-cleanup`, con `snooze -t`. Esperan 10 minutos tras el arranque y corren con prioridad baja | ✅ |
| `/tmp` | Se vacía en cada arranque. Void no lo hace, y en un sistema instalado `/tmp` está en el disco | ✏️ ✅ |
| Arranque | dracut del #18, sin nouveau (pesa más de 100 MiB con su firmware y carga antes de elegir el modo de video). El cierre de Plymouth va con el tema, en `pulso-plymouth` (sección 4) | ✅ |
| Si el escritorio no llega | El servicio `pulso-desktop-check`: pasa solo al modo gráfico seguro, y si eso no alcanza dice en la consola qué hacer (sección 4) | ✏️ ✅ |
| Si falla un disco | La consola de emergencia, la de la etapa 1 y la del initramfs, a la vista y con una explicación (sección 4) | ✏️ ✅ |
| Sonido | Los enlaces de PipeWire (2.2) | ✅ |
| Discos | Regla de `udev` con BFQ para los mecánicos (#41) | ✅ |
| Lista de servicios | Una carpeta, `/usr/share/pulso/servicios/`, con un archivo por paquete: así cada escritorio agrega el de su pantalla de inicio. La leen la ISO, `--post-copia` y las pruebas. `elogind` y `polkitd` no van: los arranca D-Bus (#22) | ✏️ ✅ |
| Sesiones | Al cerrar la sesión se cierran todos sus programas (`KillUserProcesses=yes`). Void lo trae apagado, y PipeWire quedaría corriendo y se cruzaría con el de la sesión siguiente | ✏️ ✅ |
| Modo gráfico seguro | El script de la etapa 1 que lee `pulso.video=`, elige según la gráfica y escribe en `/run/pulso/` lo que Xorg y LightDM tienen que cargar. Un módulo de dracut hace que el initramfs tampoco cargue controladores. Lo usan igual la live y el sistema instalado (reglas en la sección 4) | ✏️ ✅ |
| Dependencias | Lo que el sistema instalado necesita aunque el instalador también lo use: GRUB para BIOS y para UEFI (`grub`, `grub-x86_64-efi`, `grub-i386-efi`, `efibootmgr`), `os-prober`, `cryptsetup`, `e2fsprogs`, `dosfstools`. Si solo colgaran de `pulso-live` se irían con él, y un disco cifrado no abriría después del siguiente kernel | ✏️ 📖 |

### Regla: ningún archivo de otro paquete ✏️ ✅

xbps no siempre avisa cuando dos paquetes traen el mismo archivo. Si van
en la misma transacción, falla **la actualización entera** (código 17).
Si van en momentos distintos, gana el último sin decir nada. Un archivo
de Pulso puesto en la carpeta de otro paquete puede chocar el día que
Void agregue uno igual.

Por eso `pulso-zram` y `pulso-earlyoom` son servicios propios, en vez de
retocar `/etc/sv/zramen/conf`, que es de `zramen`. Y la CI compara las
listas de archivos, porque xbps no alcanza.

### `pulso-desktop-xfce`

- **Los ajustes van en una carpeta propia** (`/etc/xdg/pulso`), que XFCE
  lee antes que `/etc/xdg`. No se usa `/etc/skel`: así una mejora puede
  llegar también a las cuentas que ya existen, sin pisar lo que cada
  persona cambió (lo comprueba F1-5).
- **Los programas que alguien puede querer quitar van sueltos**
  (Firefox, mpv, el visor de PDF), no como dependencias: xbps no deja
  quitar una dependencia (✅ código 19).
- **Aspecto:** fondo y pantalla de inicio del kit, icono de Pulso en el
  menú, tipografía Inter, y tema e iconos con los colores de la marca
  (más abajo).
- ✏️ **`xf86-video-vesa`** cuelga de aquí, no de `pulso-live`: el sistema
  instalado lo sigue usando en modo gráfico seguro.
- ✏️ **Xorg y LightDM no miran `/run`.** Este paquete trae un enlace en la
  carpeta de cada uno hacia lo que escribió la etapa 1. En modo normal
  los dos archivos también existen, con solo un comentario: así nunca
  hay un enlace roto.
- ✏️ **`logind-check-graphical=false` se escribe solo en modo seguro.** En
  modo normal LightDM sigue esperando a que la gráfica esté lista, y no
  puede abrir Xorg antes que DRM.
- ✏️ ✅ **`XDG_CONFIG_DIRS`** se pone en
  `/etc/profile.d/50-pulso-xdg.sh`, que antepone `/etc/xdg/pulso` a lo
  que haya. No toca `/etc/lightdm/Xsession`, que es de Void y lee ese
  archivo, y sirve igual para `startx`, LXQt y Plasma.
- ✏️ ✅ **La pantalla de inicio salía en inglés:** runit arranca los
  servicios sin idioma. El de LightDM lee `/etc/sv/lightdm/conf` antes de
  abrirlo. Void no lo trae; lo pone este paquete, con el idioma de
  `/etc/locale.conf`. El selector de idioma de esa pantalla no va: en Void
  la sesión usa siempre el del sistema, y elegir otro no cambiaba nada.
- ✏️ ✅ **Las carpetas personales salían en inglés** (`Downloads` y no
  `Descargas`). `xdg-user-dirs` 0.20 busca sus traducciones en la primera
  carpeta de `XDG_DATA_DIRS` que tenga una `locale`, y Void trae vacía
  `/usr/local/share/locale`. El mismo `50-pulso-xdg.sh` antepone una
  carpeta de Pulso con un enlace a las traducciones del sistema. El error
  es de ese programa: cuando lo corrija, el enlace sobra.

### El aspecto, en dos paquetes propios ✏️

Van aparte del escritorio porque LXQt los usará también, y porque los
iconos pesan más y casi no cambian.

- **`pulso-artwork`:** el tema, los fondos y el logo. No se copia un tema
  ajeno para mantenerlo: el paquete toma el tema oscuro que ya traen GTK
  3 y GTK 4 y le cambia los grises por el azul noche de la marca, y el
  azul por el suyo. Si un GTK nuevo cambia tanto que la receta no sirve,
  la compilación falla y avisa.
- **`pulso-icon-theme`:** los iconos de elementary-xfce, con las carpetas
  en azul (7 MB para bajar, 21 en el disco).
- **La tecla Windows abre el menú** y sigue sirviendo con las flechas
  para acomodar ventanas. Ponerla como atajo de XFCE rompe lo segundo;
  lo hace `xcape`.
- **El fondo:** XFCE lo guarda por monitor, así que no hay un ajuste que
  valga para todos. Pulso reemplaza el de fábrica, como hace con el
  nombre del sistema.

### Qué cambios llegan a las cuentas que ya existen ✅

Probado con XFCE 4.20, la misma versión de Void: el archivo de cada
persona guarda solo lo que cambió, y lo demás se lee del nuestro cada vez
que entra. Con tres excepciones:

- **Los atajos de teclado** se copian a la cuenta la primera vez. Un
  cambio nuestro solo llega a cuentas nuevas.
- **El administrador de ventanas** escribe en la cuenta todos los ajustes
  suyos que nosotros no traigamos, con su valor de fábrica. Por eso van
  todos en nuestro archivo desde la primera versión, también los que
  quedan igual: si no, después no se podrían cambiar.
- **Los programas fijos de la barra** también se copian la primera vez.

---

## 4. Parte 3: ISO Ligera con XFCE

### Qué entra

- ✏️ ✅ **Paquete `pulso-live`.** Todo lo que solo sirve en la live
  (Calamares, instalador de texto y su lanzador) cuelga de él.
  `--post-copia` lo quita con una orden y con él se van Calamares y las
  bibliotecas que nadie más usa. Queda poco que limpiar a mano (#25b). La
  elección de la gráfica no va ahí, porque el sistema instalado la sigue
  usando: es de `pulso-base`.
- **Para que esa orden funcione**, Calamares entra solo como dependencia
  de `pulso-live`, nunca en la lista de paquetes de la ISO. Los programas
  de la persona, al revés: en la lista, marcados como pedidos a mano. La
  CI compara lo que se quita con esa lista.
- ✏️ ✅ **La ISO la arma `iso/construir.sh`**, no `void-mklive`. Casi
  todo lo que hacía ya lo trae `pulso-live`, y lo demás había que
  cambiarlo: ponía el usuario en la imagen que después se instala, y
  guardaba el sistema en una imagen ext3 dentro de la SquashFS, así que
  cada archivo pasaba por dos sistemas de archivos. La ISO de la fase 0
  queda solo para la prueba de instalación, hasta la parte 4.
- ✏️ ✅ **Lo que se copia al disco está limpio.** El usuario de la live,
  sus permisos, el idioma, el teclado y la hora se escriben en la memoria
  en cada arranque. En la imagen original no hay nada de eso.
- **Recortes de la fase 0:** initrd sin red ni los controladores de video
  más pesados (nouveau, amdgpu y xe, que cargan apenas arranca el
  sistema), firmware de servidores fuera desde el primer paquete y sin
  LibreOffice.
- ✅ **Límite de tamaño:** la CI falla si pasa de 2 GiB. La primera ISO
  armada con Void de verdad pesa **1.429 MiB** (la de la fase 0, 2.398):
  quedan 619 libres. LXQt, que entra en la fase 4, agregaría unos 54.
- ✏️ ✅ **Visor de PDF: Evince.** De los tres que se midieron es el más
  liviano: agrega 9 MiB a la ISO, contra 17 de `qpdfview` y 39 de
  `xreader`. No trae WebKit.
- ✏️ ✅ **Un solo menú, con GRUB en BIOS y en UEFI** (`iso/menu.sh`), en
  los tres idiomas y con la marca. `void-mklive` pone isolinux en BIOS:
  serían dos menús que mantener, y el equipo instalado usa GRUB. Trae
  Pulso, el modo gráfico seguro, la copia a la memoria y, en "Otras
  opciones", dos que ahorran horas: **comprobar la memoria USB** (si
  quedó mal grabada, la instalación falla a mitad de camino) y **probar la
  RAM** con Memtest86+. El instalador de texto se suma en la parte 6.
- ✅ **Arranca como DVD, como memoria USB y desde Ventoy**, en BIOS y en
  UEFI de 64 y de 32 bits (hay equipos de 64 bits con UEFI de 32).
- ✏️ ✅ **Copiar a la memoria** muestra cuánto falta en la animación, avisa
  en el escritorio cuándo se puede sacar la memoria USB y la suelta de
  verdad. Si la RAM no alcanza (tiene que sobrar 1 GiB) lo dice y sigue
  desde la memoria USB, en lugar de detenerse en una consola.
- ✏️ ✅ **Si la memoria USB no aparece**, al minuto se explica qué hacer.
- ✏️ ✅ **Plymouth definitivo**, en su propio paquete, `pulso-plymouth`:
  el diseño ya aprobado, con menos memoria y con el fondo entero también
  en 6.12. No hizo falta un Plymouth más nuevo (más abajo).
- **Zram de la live**, etiqueta `PULSO_LIVE` (con la de Void, dos USB
  conectados se confunden) y usuario `pulso` con clave `pulso` para las
  consolas de texto.

### Modo gráfico seguro

- ✏️ Se pide con `pulso.video=seguro`, no con `nomodeset`: con esa
  palabra, void-mklive apaga LightDM.
- ✅ En BIOS usa `vesa` y `logind-check-graphical=false`, probado en la
  GT 740 real. ✏️ 📖 En UEFI, Xorg dibuja con `fbdev` en la pantalla que
  dejó encendida el firmware. No es `simpledrm`, como decía el plan: el
  kernel de Void lo trae, pero no le entrega esa pantalla.
- **Una Kepler como gráfica principal lo elige sola.** La decisión se
  toma en la etapa 1, antes de cargar nouveau, que ya no está en el
  initrd. Es `lazaro-graficas` con esa regla nueva: la GT 740 llegaría al
  escritorio sin tocar el menú, y con `pulso.video=normal` se puede pedir
  lo contrario. En un portátil con Intel o AMD manejando la pantalla,
  como el K53SV, nouveau carga normal.
- ✏️ **También lo eligen solas** una NVIDIA de antes de 2007, una que no
  se reconoce, y cualquier gráfica para la que este kernel no traiga
  controlador (una VIA, o una Intel más nueva que el kernel). Sin
  controlador, LightDM esperaría para siempre con la pantalla en negro.
- ✏️ ✅ **Y si el controlador existe pero falla**, el equipo pasa solo a
  ese modo a los 20 segundos, sin reiniciar (más abajo).
- ✏️ **En modo seguro el equipo no se suspende**, tampoco al cerrar la
  tapa. Al despertar, sin controlador, la pantalla se quedaría en negro.
- **La animación** se ve también en este modo si el equipo arranca con
  UEFI. ✏️ En BIOS no: GRUB le deja al kernel la pantalla en modo de texto,
  a propósito. Así Xorg elige la mejor resolución que ofrece la tarjeta; si
  no, quedaría en la del menú.
- ✏️ ✅ **Sin animación, la pantalla no queda en negro.** En una BIOS sin
  controlador de video (la GT 740, por ejemplo) se cierra Plymouth, y la
  consola avisa que Pulso está arrancando, en el idioma del sistema, con
  los mensajes del arranque debajo. Si el disco está cifrado, dice dónde
  escribir la clave: el pedido de `cryptsetup` está en inglés, y mientras
  se escribe no se ve nada.
- ✏️ ✅ **Y se ve desde el principio.** Si no hay controlador, Plymouth
  espera 8 segundos por si aparece uno. En la CI el equipo ya estaba en la
  pantalla de inicio para entonces, sin haber mostrado nada; con disco
  cifrado, también se habría demorado el pedido de la clave. Con el modo
  seguro elegido en el menú, ahora no espera. Si lo eligió el equipo solo
  la espera sigue, porque lo decide después de abrir la animación.

### La pantalla de arranque (`pulso-plymouth`) ✏️ ✅

- **Las imágenes las dibuja la compilación del paquete**, desde el
  isotipo del kit: 39, que pesan 1,4 MiB. En el repositorio va solo el
  isotipo.
- **25 cuadros por segundo** en lugar de 50: se ve igual, y un equipo
  viejo gasta casi la mitad. Además corre con la prioridad más baja: solo
  usa el procesador que el arranque deja libre.
- **Memoria:** 20 MiB en la prueba (1280x800), contra 28 del tema de la
  fase 0. Depende de la pantalla: 12 MiB a 1024x600, 26 a 1920x1080 y 69
  en una 4K. Se libera al llegar la pantalla de inicio.
- **El fondo queda entero con 6.12 y con 6.18:** el tema lo pinta otra vez
  durante el primer medio segundo.
- **Cómo se cierra.** La fase 0 usaba `plymouth quit --retain-splash`, y
  resultó mala idea: la imagen no queda (sale negro), y si LightDM falla
  la consola de texto no se ve nunca más. Ahora, al final de la etapa 1,
  se pasa a la consola 7, donde LightDM abre Xorg, se la pinta del color
  de la marca y ahí se cierra Plymouth. Xorg arranca sin fondo y LightDM
  pone el logo quieto, en el mismo lugar y del mismo tamaño que en la
  animación, hasta que aparece la pantalla de inicio o, si abre solo, el
  escritorio. En la primera ISO con Void de verdad ese lugar lo ocupaba
  una pantalla vacía de 3 a 10 segundos, y en un equipo viejo serían más:
  parecía trabado. Entre la animación y el escritorio no se ve la
  consola. El logo lo pone `xwallpaper`, que además deja anotado cuál es
  el fondo: sin eso, cuando el escritorio abre solo (como en la live),
  xfwm4 lo tapaba de negro varios segundos.
- **No puede frenar el arranque:** con Plymouth colgado a propósito, el
  equipo siguió a los 7,5 segundos.
- **Se elige en `/etc/plymouth/plymouthd.conf`.** Si la persona pone otro
  tema, las actualizaciones lo respetan.

### Si algo falla antes del escritorio ✏️ ✅

Sin esto, en todos estos casos queda una pantalla negra o la animación
girando sin fin. Los textos salen en español, inglés o portugués, según
el idioma del sistema, y están escritos para la letra de la consola, que
no tiene todos los acentos del portugués.

| Qué falla | Qué pasa |
|---|---|
| Ningún controlador se hace cargo de la gráfica | A los 20 segundos se pone el modo gráfico seguro y LightDM arranca de nuevo, sin tocar nada |
| El escritorio no llega en un minuto | Aparece la consola, con lo que pasa y qué hacer: elegir el modo gráfico seguro al reiniciar, o entrar ahí mismo. Si LightDM se cae una y otra vez, se lo detiene para que se pueda leer. Si al final el escritorio llega, el aviso se borra |
| Un disco no se puede revisar o montar | La consola de emergencia de Void, que antes quedaba detrás de la animación, con las cuatro órdenes que hacen falta y el nombre del disco del sistema ya puesto |
| Hay otro disco cifrado (`/etc/crypttab`) | Se quita la animación antes de que Void pida la clave en texto |
| El disco del sistema no aparece | dracut lo espera un minuto (de fábrica son tres) y dice qué revisar. El tiempo que la persona tarda en escribir la clave no cuenta |

### Falta comprobar

- 🔎 **La animación en un equipo real.** Todo lo de arriba se midió en
  QEMU. Se ve por primera vez con la 0.1, en el K53SV y en la GT 740.
- 🔎 **Rufus en "modo ISO"** y otros programas que copian los archivos en
  lugar de grabar la ISO. El menú y las rutas están pensados para que
  funcione, pero no se probó: la página de descarga va a recomendar
  Ventoy, balenaEtcher o el "modo DD" de Rufus.

---

## 5. Parte 4: instalador

### Qué entra

- **`pulso-install --post-copia`**, desde el prototipo que pasó la
  fase 0, y **`pulso-calamares`** con `pulsoextras`, la marca y el parche
  de los botones en inglés. Textos en español, inglés y portugués.
- ✏️ **Sin internet.** `pulso-base` y el escritorio ya vienen en la ISO:
  no hay nada que bajar.
- ✏️ **El modo gráfico seguro se hereda.** Si la live arrancó así, el
  sistema instalado también. Si no, el primer arranque de una GT 740
  sería una pantalla negra. La marca es una sola, `pulso.video=seguro` en
  `/etc/default/grub`: la configuración de Xorg se arma en cada arranque
  a partir de ella y no queda guardada en `/etc/X11`. En la fase 2,
  `pulso-drivers` vuelve al modo normal con quitar esa palabra. Lo que la
  lee está en `pulso-base`, así que sigue ahí después de quitar
  `pulso-live`.
- ✏️ ✅ **El menú de arranque lo instala `--post-copia`, no Calamares.** Su
  módulo, en un equipo con BIOS, dejaba un aviso en el registro, no ponía
  GRUB y seguía: el instalador terminaba con "Listo" y el equipo no
  arrancaba. Así, además, los dos instaladores hacen lo mismo y una falla
  se ve en la pantalla. En UEFI queda también una copia en la ruta que
  prueban todos los equipos (`EFI/BOOT/BOOTX64.EFI`), porque muchos de
  antes de 2015 olvidan las entradas nuevas. La que hubiera se guarda al
  lado.
- ✏️ ✅ **El menú del sistema instalado lleva una entrada "modo gráfico
  seguro".** El aviso del minuto (sección 4) manda a elegirla. La arma un
  script de `/etc/grub.d/` (`11_pulso`, de `pulso-grub`), que toma la
  primera entrada y le agrega `pulso.video=seguro`: así sigue al kernel
  más nuevo. Si el equipo quedó en modo seguro, ofrece el normal. No hay
  entrada de rescate: con la cuenta `root` cerrada, no dejaría entrar.
- ✏️ **El initramfs se arma después de poner el idioma.** Lleva adentro el
  de `/etc/locale.conf`, y con él explica qué hacer si el disco del
  sistema no aparece.
- ✏️ **`--post-copia` corre desde una copia propia**, fuera de los
  archivos de `pulso-live`, porque lo borra a mitad de camino.
- ✏️ **GRUB:** `GRUB_DEFAULT=saved` apuntando a la primera entrada, que
  es siempre el kernel más nuevo. Si quedara guardado el nombre de una
  versión, los kernels nuevos no se usarían nunca hasta que la fase 2
  traiga `60-pulso-kernel`.
- ✏️ **Windows al lado:** GRUB trae apagada la búsqueda de otros
  sistemas, así que `--post-copia` pone `GRUB_DISABLE_OS_PROBER=false`, y
  `os-prober` queda instalado para que Windows siga en el menú con cada
  kernel nuevo. El destino monta `/run/udev`, como en la fase 0: sin eso,
  `os-prober` no reconoce la partición EFI desde el `chroot` (📖). El
  reloj pasa a hora local solo si se encontró un Windows (#65), junto con
  la zona en `rc.conf`: sin ella, Void toma esa hora como universal.
- ✏️ ✅ **Un Windows en pausa no se toca.** Con el "Inicio rápido", que
  viene encendido, "Apagar" no lo apaga: guarda en el disco cómo ve su
  partición y sigue desde ahí la próxima vez. `ntfsresize` no lo mira, y
  Calamares se la achicaba igual: Windows podía dañarla al volver. Ahora
  el instalador se detiene y explica cómo apagarlo del todo.
- ✏️ **`sudo` para la persona.** La fase 0 decía que la elevación iba por
  polkit. Va por los dos: las ventanas piden la clave con polkit, y en
  una terminal, con la cuenta `root` cerrada, hace falta `sudo`. Es un
  solo archivo de `pulso-base`, para el grupo `wheel`.
- ✏️ **El disco:** sin anotar cada lectura (`noatime`); `/tmp` en el disco
  y no en la memoria, que en estos equipos es poca; las particiones, en
  múltiplos de 1 MiB; y el `fstab`, ordenado, porque runit monta en ese
  orden. Con cifrado, el TRIM de cada semana llega al SSD
  (`rd.luks.allow-discards`), como en Debian y Fedora: a cambio, quien
  tenga el disco puede saber cuánto lugar libre hay.
- ✏️ **Queda el registro** de la instalación, `/var/log/pulso-install.log`,
  que solo lee el administrador. No lleva ninguna clave.
- **Pasos 5, 6 y 8 del 2.3** (`pulso-hwprofile`, `pulso-drivers`,
  `pulso-postinstall`): son de la fase 2, y se agregan ahí.

### La pantalla de particiones ✏️ 📖

En la fase 0 el particionado era simulado: la pantalla real de Calamares
no se probó nunca. Lo que dice su código:

- `partitionLayout` crea siempre las mismas particiones, con o sin
  cifrado. `noEncrypt` deja `/boot` sin cifrar, pero no existe "solo si
  hay cifrado".
- Sin tocarlo, **todas** las instalaciones llevarían `/boot` aparte. En
  un disco MBR con tres particiones primarias no habría lugar para las
  dos nuevas (el máximo es cuatro).
- **Solución:** un parche corto en `pulso-calamares`, para que `/boot`
  (ext4, 1 GiB) aparezca solo con cifrado. Quedan los dos esquemas que ya
  arrancaron en la fase 0.
- Además: solo ext4, sin LVM, sin partición de intercambio (hay zram),
  LUKS2, y sin el aviso de "`/boot` no está cifrada", que es a propósito.

✏️ ✅ Con la pantalla real aparecieron casos en los que Calamares seguía y
fallaba a mitad de la instalación, con el disco ya tocado. El mismo parche
los mira antes, y dice qué hacer:

| Qué pasa | Qué dice |
|---|---|
| El disco quedaría con más de cuatro particiones primarias | Cuántas caben, y que sin cifrar se necesita una menos |
| Windows está en pausa | Cómo apagarlo del todo |
| El equipo es UEFI, pero la memoria USB arrancó en modo BIOS | Elegir el renglón que dice UEFI en la lista del equipo |
| A mano: `/` cifrada sin `/boot` aparte | GRUB no podría leerla: qué partición crear |
| A mano: falta la partición EFI, o la de GRUB en un disco GPT con BIOS | Qué partición crear, de qué tamaño y con qué marca |

### Si el instalador se cae ✏️ ✅

- **Las láminas se dibujan sin OpenGL.** En la máquina de ensayo, el
  controlador de video cerraba el instalador al empezar a copiar.
- **Se puede abrir otra vez.** Un aviso lo dice, y al abrir se suelta el
  disco que quedó montado: sin eso, "Borrar el disco" desaparecía de la
  pantalla.
- **Cerrar la tapa no suspende** el equipo mientras se instala: al volver,
  la memoria USB podría no estar.
- **La pantalla de particiones ya no se cierra sola.** Al marcar "Cifrar
  sistema" o cambiar de opción, Calamares rehace las particiones en un
  hilo aparte mientras la ventana las dibuja: en el laboratorio se cayó
  una vez cada 400 clics. El parche hace las dos cosas en el mismo hilo,
  una después de la otra. Después aguantó 1400 cambios sin caerse.

### LUKS2 con poca memoria ✏️ 📖

Calcular la clave de LUKS2 usa hasta 1 GiB de RAM de verdad (la zram no
le sirve), tanto al crear el disco como al abrirlo. cryptsetup se limita
solo cuando queda poca memoria libre, **pero no si hay intercambio**, y
la zram de la live cuenta como intercambio.

- **El límite se pone al crear el disco**, y así sirve también para
  abrirlo: 512 MiB en todos los equipos. No hace falta `luksConvertKey`,
  y la frase de la persona no pasa por ningún otro lado.
- Calamares no deja pedirlo. `pulso-live` trae un `cryptsetup` que agrega
  `--pbkdf-memory 524288` (va en KiB) a `luksFormat` y pasa todo lo demás
  sin tocar.
- ✏️ 📖 **Va en una carpeta propia, y la live lo monta encima del de
  Void al arrancar**, solo en la memoria. Ponerlo primero en el `PATH`,
  como se pensaba, no alcanza: `kpmcore` busca los programas únicamente en
  `/`, `/usr` y `/usr/local`, sin mirar el `PATH`. Desde ahí llama al
  original, que sigue en la imagen sin tocar de la live. Así no hace falta
  un parche en `kpmcore`, el paquete de Void queda entero y lo que se copia
  al disco no lo lleva.

### Falta comprobar

- 🔎 LUKS2 en un equipo de 2 GiB, al crear el disco (con la live y
  Calamares abiertos) y al abrirlo (en el initramfs, antes de que exista
  la zram). F1-10 mira las dos cosas por separado.
- 🔎 Que el disco cifrado que crea Calamares tenga de verdad ese límite:
  F1-10 lo lee del encabezado LUKS2.
- 🔎 Los parches en Calamares 3.4.3, que es la que compila la CI. Se
  hicieron con la 3.3.15, y la pantalla de particiones no cambió entre las
  dos.
- 🔎 Una marca de equipo que no deje agregar entradas a la lista de
  arranque de la UEFI. Queda la copia en la ruta de todos, pero no hay
  dónde probarlo.

---

## 6. Parte 5: `pulso-fixes` y `pulso-updater`

### La secuencia del actualizador ✏️

| Paso | Qué hace | Por qué |
|---|---|---|
| 1 | `xbps-reconfigure -a` | ✅ Tras un corte de luz a mitad de una actualización, el siguiente `xbps-install -Su` **dice que todo está bien** (código 0) y deja paquetes sin configurar. Un kernel nuevo quedaría sin initramfs. Esta orden lo termina |
| 2 | `xbps-install -S` | ✅ **Sin internet también termina en 0.** El actualizador lee las líneas `ERROR: [reposync]`; si no, diría "todo al día" sin conexión. Si solo falla el repositorio de Pulso, reintenta tres veces, cada 5 segundos |
| 3 | `xbps-install -uy xbps`, si hay uno nuevo | 📖 Sin eso, el paso 5 se niega |
| 4 | Actualiza `pulso-fixes` y corre los arreglos de "antes" | #49 |
| 5 | `xbps-install -uy`, con la entrada cerrada | ✅ Sin `-S`: toda la corrida usa el índice del paso 2. Si el espejo ya quitó un paquete de esa lista, xbps se detiene sin cambiar nada, y se vuelve al paso 2 una sola vez |
| 6 | Instala los paquetes que pida un arreglo | ✏️ Cierra lo que quedó abierto en la sección 14 del plan: el sistema ya está entero, así que no es una actualización parcial, y todavía no se reinició |
| 7 | Arreglos de "después" y Flatpak, si está | #49 |
| 8 | Quita kernels viejos | ✏️ Ver abajo |
| 9 | Aviso de reinicio y de programas con librerías viejas | #49 |

- ✏️ **Kernels viejos.** Void deja en el disco los archivos de cada
  versión del kernel (solo el initramfs son 29 MB). Con cifrado, `/boot`
  mide 1 GiB: en unos meses se llena y la actualización falla. No puede
  esperar a `pulso-cleaner` (fase 3): se conservan el kernel en uso y el
  último de cada serie, y los demás se quitan uno por uno con
  `vkpurge rm VERSIÓN`.
- **La ventana** es la de `lazaro-actualizador`: lee un registro en vez
  de estar conectada al motor, así que cerrarla no corta nada. Dice con
  palabras qué pasó: sin internet, disco lleno u otro programa
  instalando.
- ✏️ ✅ **Cerrar la sesión tampoco la corta.** elogind cierra todo lo que
  se abrió en ella, también lo que corre como `root`: una actualización
  quedaría a la mitad. Por eso el motor, al empezar, sale del grupo de la
  sesión (escribe su número en `/sys/fs/cgroup/elogind/cgroup.procs`).
  Probado con elogind 252.24, de la misma serie que el de Void.
- ✏️ ✅ **Otro xbps abierto.** xbps espera sin límite a que el otro
  termine, y si el otro quedó colgado no termina nunca. El motor mira el
  candado antes de empezar, dice qué programa lo tiene y espera hasta dos
  minutos, con un botón para cancelar. Cancelar a xbps mientras espera no
  cambia nada en el disco.
- ✅ Si la persona cambió un archivo de configuración, xbps lo respeta y
  deja el nuevo al lado (`archivo.new-VERSIÓN`).

### `pulso-fixes`

Port de `lazaro-arreglos` con las reglas de su `LEEME.md` y la línea
`# Momento: antes|despues`. Desde la versión 0.1 rige la regla de
`CLAUDE.md`: un cambio en la instalación que los equipos ya instalados
necesitan va con su arreglo en el mismo PR.

Como se actualiza antes que el resto (paso 4), es siempre un paquete
`noarch` de scripts de `sh`, sin bibliotecas ni dependencias. Así nunca
deja el sistema a medio actualizar. La CI falla si deja de cumplirse.

### La prueba de actualización

- **En cada PR:** el disco que dejó la prueba del instalador se
  actualiza a los paquetes del PR y se reinicia.
- **Una vez por semana**, desde la 0.1: se instala la última ISO
  publicada y se actualiza al Void de ese día. Es la que avisa cuando
  Void rompe algo, antes de que lo cuente un usuario.

---

## 7. Parte 6: instalador de texto

- Port de `lazaro-instalar-texto`. Particiona solo (disco entero, ext4 o
  LUKS) y llama **al mismo** `--post-copia`. Con cifrado le pasa a
  `cryptsetup` el límite de memoria de forma explícita, sin depender del
  que trae `pulso-live`.
- 📖 runit elige el grupo de servicios por una palabra de la línea del
  kernel: la entrada del menú agrega `pulso-texto`, que no abre LightDM
  y pone el instalador en la primera consola.
- Si el escritorio de la live no abre, la consola dice cómo empezarlo.

---

## 8. Pruebas de la fase 1

Las de la fase 0 siguen corriendo, salvo las que reemplaza una de aquí.

| # | Parte | Prueba | Pasa si |
|---|---|---|---|
| F1-1 | 1 | Firma | con la clave puesta instala sin preguntar; con otra clave o con un paquete cambiado, se niega |
| F1-2 | 1 | Publicación | todo se instala desde la dirección real; una versión repetida se rechaza; funciona varias veces seguidas; si se corta la subida o el cambio de índice, sigue sirviendo lo anterior |
| F1-3 | 2 y 3 | Los paquetes de Pulso en un Void limpio, con `base-files` ya instalado | ningún archivo de otro paquete, comparando con todo lo que publica Void; `xbps-pkgdb -a` sin quejas; el nombre y el fondo siguen después de actualizar `base-files` y `xfdesktop`; el tema de arranque es el de Pulso, y si la persona elige otro queda ese |
| F1-4 | 2 | Sistema en marcha, en QEMU | zram, earlyoom, `sysctl`, sonido, registros y hora como dice la tabla; una tarea atrasada corre al encender; sin memoria se cierra el programa que la ocupa y no el escritorio |
| F1-4, con fallas | 3 | Cinco arranques: sin controlador de video, sin escritorio, con otro disco cifrado, con un disco que no se puede montar y sin el disco del sistema | el primero llega a XFCE solo; en los demás, la pantalla dice qué pasó y qué hacer, y lo que se escribe se ve |
| F1-5 | 2 | XFCE | una cuenta nueva sale con los ajustes de Pulso; una mejora llega a otra que ya existía y respeta lo que cambió; la tecla Windows abre el menú |
| F1-6 | 3 | Tamaño (reemplaza a F0-15) | la ISO pesa menos de 2 GiB, y quitar `pulso-live` no se lleva ningún programa de la persona |
| F1-7 | 3 | Arranque de la live (reemplaza a F0-1) | la misma ISO que se publica llega a XFCE con 2 GiB de RAM: en BIOS, UEFI y UEFI de 32 bits; como DVD, memoria USB y desde Ventoy en sus dos modos; en los tres idiomas, con su teclado y su hora. Copiada a la memoria sigue andando sin la memoria USB. Sin memoria USB, explica qué hacer |
| F1-7, gráfica lenta | 3 | En modo normal, la gráfica tarda 5 segundos en aparecer (va en F1-4) | LightDM la espera |
| F1-8 | 3 | Modo gráfico seguro desde el menú | llega a XFCE a 1024x768 o más, en BIOS y UEFI. Que una Kepler lo elija sola lo mira F1-3 con equipos simulados |
| F1-9 | 3 y 4 | Pantalla de arranque, en un sistema instalado, con BIOS y UEFI, ext4 y LUKS (reemplaza a F0-16; va en F1-10) | fondo entero con los dos kernels; un punto por cada tecla de la clave; de la animación a la pantalla de inicio no se ve la consola |
| F1-10 | 4 | Instalación desde la ISO: un programa lee cada pantalla y hace clic, en los tres idiomas | ext4 y LUKS, en BIOS y UEFI, sin red y con 2 GiB de RAM; al terminar se reinicia; el disco cifrado también abre con 2 GiB |
| F1-11 | 4 | Sistema instalado, mirado por dentro con la cuenta que se creó | sin restos de la live y con todos los programas de la lista; servicios de la lista, ni uno más; el idioma, el teclado, la zona y la clave que se eligieron; arrancan los dos kernels; hereda el modo seguro, ya sin `pulso-live`; en UEFI arranca aunque el equipo olvide su lista |
| F1-12 | 4 | Al lado de Windows, en BIOS y en UEFI | si está en pausa, el instalador se detiene; apagado, sus archivos quedan enteros, se abre desde el menú y el reloj pasa a hora local; sin Windows, el reloj queda en UTC |
| F1-13 | 5 | Actualización | corre la secuencia entera, borra los kernels que sobran y vuelve a arrancar |
| F1-14 | 5 | Problemas al actualizar | sin red, sin el índice de Pulso, con el disco lleno, con otro xbps abierto o con un corte a la mitad: lo dice, y el segundo intento termina. Si se cierra la sesión a la mitad, termina igual |
| F1-15 | 6 | Instalador de texto | sin escritorio, deja el mismo sistema que F1-10 |
| F1-16 | 0.1 | ASUS K53SV | dibuja la Intel, y andan el wifi, el sonido, el panel táctil, el brillo, la batería, la suspensión (ida y vuelta) y la primera actualización |

La F1-16 es una sola visita al equipo: la guía va en orden, y un programa
junta los datos en un archivo para no depender de las fotos. En la
suspensión mira aparte a `nouveau`, que maneja la NVIDIA secundaria y es
donde más se cuelgan estos portátiles al despertar; si pasa, se repite
con `nouveau.runpm=0`, que no la apaga. Con la misma
ISO, un arranque en la GT 740 confirma que el modo seguro se elige solo
(F1-8): tiene que llegar al escritorio sin tocar el menú.

---

## 9. Lo que queda fuera de la fase 1

- **Fase 2:** NVIDIA, Broadcom, firmware y microcódigo según el equipo,
  Bluetooth, el arranque de prueba de kernels nuevos (#52) y el aviso de
  Secure Boot. Hasta entonces, si un kernel nuevo no arranca hay que
  elegir el otro en el menú de GRUB.
- **Fase 3:** la bienvenida, los espejos, la limpieza completa, los
  idiomas y el aviso automático de que hay actualizaciones.
- **Fase 4:** impresoras, Flathub, LXQt, Plasma y la ISO Completa.

---

## 10. Lo que cambia en el plan

| Punto | Antes | Ahora | Por qué |
|---|---|---|---|
| #56 | Firmar el índice y cada paquete | Se firma cada paquete; el índice solo lleva la clave pública | `xbps-rindex --sign` no firma el índice |
| #56 | La clave va puesta para que xbps no se detenga | Además, xbps siempre con la entrada cerrada | Una línea vacía acepta una clave desconocida |
| 2.2 | `zramen` y `earlyoom` con sus servicios de Void | Servicios propios de Pulso que usan esos programas | No tocar archivos de otro paquete |
| #25b | Limpiar los restos de la live uno por uno | Un paquete `pulso-live` que se quita con una orden | Menos que olvidar |
| 2.3 | `--post-copia` instala `pulso-base` y el escritorio | Ya vienen en la ISO: solo se comprueban | Instalar sin internet |
| #57 | La ISO se hace con `void-mklive` | La arma `iso/construir.sh` | Ponía cosas de la live en la imagen que se instala, y apagaba LightDM en el modo seguro |
| #57 | isolinux en BIOS y GRUB en UEFI | GRUB en los dos | Un solo menú, el mismo del equipo instalado |
| #28 | Modo seguro en la live | También en el sistema instalado, y automático en Kepler y donde el kernel no trae controlador | Evitar el primer arranque en negro |
| #28 | En UEFI dibuja `simpledrm` | Dibuja Xorg con `fbdev` | El kernel de Void no le entrega la pantalla a `simpledrm` |
| #28 | Lo elige la persona, o la etapa 1 según la gráfica | También se pone solo a los 20 segundos, si ningún controlador respondió | Hay gráficas con controlador que no funciona |
| (no estaba) | Una pantalla negra, o una consola en inglés detrás de la animación | Qué pasó y qué hacer, en el idioma del sistema | Es el momento en que la persona no tiene a quién preguntarle |
| Sección 11 | Cerrar Plymouth con `--retain-splash` | Sin esa opción, y desde la consola 7 | La imagen no quedaba, y la consola no se volvía a ver |
| Sección 11 | 50 cuadros por segundo, con los PNG guardados en el repositorio | 25, y los dibuja la compilación del paquete | Se ve igual, y gasta casi la mitad en un equipo viejo |
| Sección 13 | Si el tema no alcanza, un Plymouth más nuevo | El de Void | El tema pinta el fondo otra vez y queda entero con 6.12 |
| #17 | Páginas gigantes en `madvise` con 4 GB o menos | No se toca | El kernel de Void ya viene así |
| #61 | La configuración del escritorio, en `/etc/skel` | En `/etc/xdg/pulso` | Lo de `/etc/skel` no llega a las cuentas que ya existen |
| 2.4 (notas de la fase 0) | `/boot` aparte con LUKS | Igual, pero necesita un parche en Calamares | Su diseño de particiones no distingue si hay cifrado |
| 1.1 (notas de la fase 0) | El menú de arranque lo pone el módulo `bootloader` de Calamares | Lo pone `--post-copia` | En BIOS no lo instalaba, y no lo decía |
| 1.1 (notas de la fase 0) | Sin `sudo` | `sudo` para el grupo `wheel` | En una terminal, con `root` cerrada, no había cómo administrar |
| #52 | `saved_entry` con el nombre de la versión | La primera entrada, hasta la fase 2 | Sin `60-pulso-kernel`, el kernel nuevo no se usaría |
| #49 | Secuencia de 7 pasos | Termina primero lo que quedó a medias, reconoce la falta de internet, usa un solo índice en toda la corrida e instala paquetes nuevos después de actualizar | xbps termina en 0 en los dos primeros casos |
| #19 | Los kernels viejos, en la fase 3 | Lo mínimo, en el actualizador de la fase 1 | `/boot` se llena |
| Arquitectura v3/v4, 2.2 | Un repositorio por carpeta (`current/`, `performance/`) | Un repositorio por Release (`repo`, `repo-performance`) | Una Release no tiene carpetas |

---

## 11. Recomendaciones de Julián (29-12-2026)

Todas se aplicaron. Lo que se pudo probar con xbps ya está probado. Las
seis últimas filas son de la segunda y la tercera vuelta.

| Recomendación | Qué se comprobó | Cómo queda |
|---|---|---|
| Una Release por repositorio | ✅ Un `-32bit` se instala desde el mismo índice | Todo en `repo`; solo `performance` irá aparte |
| El hueco al reemplazar el índice | ✅ Sin índice, el equipo sigue con el que tenía | Se cambia de nombre en vez de borrar, con vuelta atrás, y el actualizador reintenta |
| `xbps-pkgdb -a` y `os-release` | ✅ Con `base-files` ya instalado y sin el `noextract`, se queja. Con él no: xbps se salta esos archivos también al revisar | No hace falta reinstalar `base-files`. F1-3 lo repite con el de Void |
| `pulso-fixes` sin dependencias | Ya era así en el plan (#49) | Ahora lo exige la CI |
| `-uy` en lugar de `-Suy` | ✅ No vuelve a pedir el índice, aunque el servidor tenga uno más nuevo | Cambiado en el paso 5 |
| La espera del candado | ✅ Se sabe qué programa lo tiene, y cancelar la espera no cambia nada | Dos minutos, aviso y botón |
| Argon2id al arrancar con 2 GiB | 📖 Usa entre 64 MiB y 1 GiB de RAM de verdad | F1-10 prueba crear el disco y abrirlo; el límite, en la última fila |
| `os-prober` en el `chroot` | 📖 Necesita `/run/udev`, que ya se montaba | Encendido en GRUB, instalado siempre, F1-12 en BIOS y UEFI |
| `XDG_CONFIG_DIRS` en `profile.d` | ✅ La sesión que abre el LightDM de Void lo lee | Cambiado |
| Calamares solo dentro de `pulso-live` | ✅ Se va con él y no toca lo marcado a mano | Además, `cryptsetup` y otros tres pasan a `pulso-base`, para que no se vayan con Calamares |
| `pulso.video=seguro` como única marca | | Nada fijo en `/etc/X11` |
| nouveau al suspender el K53SV | | Se mira aparte en F1-16, con `nouveau.runpm=0` como segundo intento |
| La elección de la gráfica no puede irse con `pulso-live` | Era un cruce entre las partes 3 y 4 | Pasa a `pulso-base`; `xf86-video-vesa`, a `pulso-desktop-xfce` |
| El `.anterior` de la segunda publicación | 📖 GitHub rechaza un nombre repetido | Se borra antes del primer cambio de nombre; F1-2 publica varias veces |
| El límite de memoria de LUKS2, al crear | 📖 Con zram, cryptsetup no mira la memoria libre | 512 MiB desde la creación; ya no hace falta `luksConvertKey` ni volver a pasar la frase |
| Dónde va el `cryptsetup` de la live | 📖 `kpmcore` no mira el `PATH` | Carpeta propia, montado encima del de Void solo en la memoria de la live; el instalador de texto pasa el límite por su cuenta |
| Xorg no mira `/run`, y LightDM no puede adelantarse a DRM | Con el ajuste de LightDM puesto siempre, la carrera era posible | Enlaces a archivos que existen siempre; el ajuste, solo en modo seguro; F1-7 y F1-11 lo prueban con una gráfica lenta |
| GRUB para UEFI en `pulso-base` | 📖 `grub` no trae `efibootmgr`; lo traen los paquetes `-efi` | Los cuatro, por nombre |
