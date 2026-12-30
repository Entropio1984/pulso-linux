# Optimización progresiva para procesadores modernos (`x86-64-v3` / `v4`) en Pulso Linux

Documento de diseño para versiones futuras de **Pulso Linux** (v1.x y v2)
sobre **Void Linux (`glibc`)**. Dice cómo aprovechar las instrucciones de
los procesadores modernos sin perder compatibilidad con los equipos
antiguos y sin mantener dos distribuciones.

> **Estado:** especificación futura congelada. **No se implementa en Pulso
> v1.** Fija desde hoy las reglas, para no cerrar puertas.
>
> **Revisión del 19-12-2026.** Es la versión revisada del documento que
> entregó Julián. Los cambios y sus motivos están en la sección 7. Lo más
> importante:
>
> - una variante optimizada **desfasada** de su versión genérica rompe
>   programas **solo en los equipos modernos**;
> - con la prioridad de repositorios ya decidida, un paquete de Pulso con
>   el mismo nombre que uno de Void **frena las actualizaciones de
>   seguridad** de Void;
> - `glibc-hwcaps` no llega a los complementos (*plugins*) que se cargan
>   por ruta absoluta.

---

## 1. Principio rector: compatibilidad universal y optimización progresiva

Pulso Linux mantiene una **base universal `x86-64` (v1)**, la misma que
usa Void (que compila con `-O2 -pipe -mtune=generic`, sin `-march`). Así
cualquier equipo de 64 bits arranca, se actualiza y se recupera sin
errores de instrucción ilegal (`SIGILL`). Las optimizaciones para `v3`
(y, más adelante, `v4`) son **opcionales, selectivas, reversibles y
portables**. Solo se activan en equipos que demuestran el soporte en
tiempo de ejecución.

| Nivel | Instrucciones que suma al anterior | Procesadores (orientativo) | Política en Pulso |
|---|---|---|---|
| **`x86-64-v1`** | `CMOV`, `CX8`, `FPU`, `FXSR`, `MMX`, `OSFXSR`, `SCE`, `SSE`, `SSE2` | Todos los `x86-64`. **Solo v1:** Core 2, AMD K8 y K10 (Athlon 64, Sempron, Phenom), Atom de 64 bits de primera generación | **Base obligatoria:** arranque, `xbps`, `runit`, `glibc`, escritorio y recuperación |
| **`x86-64-v2`** | `CMPXCHG16B`, `LAHF-SAHF`, `POPCNT`, `SSE3`, `SSSE3`, `SSE4.1`, `SSE4.2` | Intel Nehalem en adelante; AMD Bulldozer y Jaguar en adelante; **también muchos Pentium, Celeron y Atom posteriores a Haswell, que no tienen AVX** | Sin repositorio aparte: lo cubre la base universal |
| **`x86-64-v3`** | `AVX`, `AVX2`, `BMI1`, `BMI2`, `F16C`, `FMA`, `LZCNT`, `MOVBE`, `OSXSAVE` | Intel Core desde Haswell (salvo los Pentium, Celeron y Atom sin AVX); Intel N100/N200 en adelante; AMD Excavator y Zen | **Objetivo de v1.x:** solo bibliotecas con `glibc-hwcaps` (sección 2.1) |
| **`x86-64-v4`** | `AVX512F`, `AVX512BW`, `AVX512CD`, `AVX512DQ`, `AVX512VL` | AMD Zen 4 en adelante; Intel con AVX-512 activo (Xeon, Ice Lake, Tiger Lake, Rocket Lake). Los Intel Core de 12.ª generación en adelante **no** lo tienen | **Experimental (v2)** |

**"Compatibles" es normativo:** la decisión depende siempre de las
instrucciones **utilizables en tiempo de ejecución** (sección 3), nunca
del nombre comercial. Un ejemplo de por qué importa para el público de
Pulso: un portátil barato con Celeron N4020 (2019) o Pentium Gold G5400
(2018) es **v2**, no v3, aunque sea más nuevo que Haswell (2013).

## 2. Mecanismos, por orden de prioridad

| Mecanismo | Prioridad | Papel |
|---|---|---|
| **`glibc-hwcaps`** | **1.ª** | El cargador dinámico elige la copia optimizada de una biblioteca compartida. Es lo único previsto para v1.x. |
| **Repositorio Pulso Performance** | Soporte | Reparte los paquetes `-hwcaps` adicionales, **con nombres propios**. Nunca reemplaza paquetes de Void. |
| **Ejecutables optimizados** | **2.ª, solo v2 y con condiciones** | Únicamente para software que Pulso ya compila por su cuenta (sección 2.3). |
| **Kernel optimizado** | **3.ª, pospuesto a v2** | Solo con mediciones propias que lo justifiquen. |

### 2.1 Bibliotecas: `glibc-hwcaps`

Desde `glibc 2.33` (Void tiene la 2.41), el cargador dinámico (`ld.so`)
busca primero en los subdirectorios `glibc-hwcaps/` de cada directorio de
búsqueda. Carga la variante más alta que el procesador puede usar
(`v4` → `v3` → `v2` → genérica):

```
/usr/lib/
├── libejemplo.so.1                    # genérica (x86-64-v1), del paquete de Void
└── glibc-hwcaps/
    ├── x86-64-v3/
    │   └── libejemplo.so.1            # paquete libejemplo-hwcaps-v3 de Pulso Performance
    └── x86-64-v4/
        └── libejemplo.so.1
```

**Alcance real.** `glibc-hwcaps` funciona con las bibliotecas que el
cargador **busca**: las dependencias (`DT_NEEDED`), lo que se abre con
`dlopen("libfoo.so.1")` por nombre, y lo que esté en `RPATH`/`RUNPATH` o
en `LD_LIBRARY_PATH`. **No** funciona con lo que se abre por ruta
absoluta. Y por ruta absoluta se cargan casi todos los complementos del
escritorio: de Qt, KDE, GStreamer, PipeWire (SPA), GTK/GIO, los
controladores de Mesa y los módulos en C de Python. Por eso la lista de
candidatas es corta (ver sección 4).

**Requisitos obligatorios:**

1. **Misma versión exacta, siempre.** La copia `v3` se carga **en lugar
   de** la genérica. Si Void actualiza `libejemplo` (con símbolos nuevos)
   y la copia de Pulso sigue en la versión anterior, los programas que
   usan esos símbolos fallan con "símbolo no encontrado" **solo en los
   equipos v3**. Es el peor tipo de fallo: depende del hardware y no se
   ve en las pruebas con equipos viejos. Reglas:
   - El paquete `-hwcaps-v3` se compila **desde la misma plantilla de
     Void, con la misma `version` y `revision`**, y lo dice en sus
     metadatos.
   - **No** se fija con `depends="libejemplo-X_Y"` exacto. En xbps, eso
     bloquea toda la actualización del sistema cuando Void sube la
     versión, porque romperá una dependencia instalada.
   - En su lugar, `pulso-updater` (paso "antes" del #49 del plan)
     **quita los `-hwcaps` que no coincidan** con la versión que va a
     quedar instalada, antes de `xbps-install -Su`. El equipo vuelve a la
     genérica, y el `-hwcaps` se reinstala solo cuando llega la
     recompilación. **Falla de forma segura:** como mucho se pierde
     velocidad unos días, nunca se rompe nada.
2. **Sin `shlib-provides`.** Los paquetes `-hwcaps` llevan
   `noshlibprovides=yes`. Si no, `xbps-src` registra la copia
   (`libejemplo.so.1`) como proveedora de esa biblioteca, y xbps podría
   darla por buena para resolver dependencias de otros paquetes.
   Verificado en el gancho `98-shlib-provides.sh` de `void-packages`.
3. **Contrato de ABI comprobado.** Para cada versión, comparar la copia
   `v3` con la genérica: mismo `SONAME`, mismos `DT_NEEDED`, mismos
   símbolos exportados y versiones de símbolos. Herramienta: `abidiff`
   (paquete `libabigail`, disponible en Void), más una comprobación con
   `readelf -d` y `readelf --dyn-syms`.
4. **`ldconfig` después de instalar o quitar.** Si la caché de `ld.so`
   queda vieja, se carga la genérica. Es seguro, pero se pierde la
   optimización.
5. **Solo si hay mejora medida.** No se crea `-hwcaps` para bibliotecas
   que ya eligen su código en tiempo de ejecución (`IFUNC`, `CPUID`) si
   las mediciones no muestran ganancia extra (sección 4).

**Portabilidad:** si el disco pasa a un equipo antiguo, todo sigue
funcionando con la genérica, sin tocar nada.

### 2.2 Repositorio Pulso Performance

- Es un repositorio **aparte y opcional**, firmado con la misma clave que
  el principal. Se activa desde `pulso-tuning`
  ("Optimizaciones para procesadores modernos"), con botón para deshacer
  (quita los paquetes `-hwcaps` y el archivo del repositorio).
- **Solo trae paquetes con nombre propio** (`libejemplo-hwcaps-v3`). Los
  archivos no coinciden con los de ningún paquete de Void.
- **Nunca un paquete con el mismo nombre que uno de Void.** Con la
  prioridad ya decidida (`00-pulso.conf` primero), xbps toma el paquete
  del **primer repositorio** que lo tiene, sin comparar versiones
  (`bestmatching=false` por defecto, verificado en `lib/rpool.c` de
  xbps). Un reemplazo de Pulso que se quede atrás **escondería las
  actualizaciones de Void**, incluidas las de seguridad, sin que nadie se
  entere. El caso de `nvidia470` es la única excepción del plan, y está
  justificada porque Void no puede compilarlo para kernels nuevos.
- El nombre de la arquitectura en xbps va en el archivo del índice
  (`x86_64-repodata`), no en la ruta. Por eso el repositorio es **otra
  Release** (sección 5), y los paquetes siguen siendo
  `x86_64` para xbps. La seguridad descansa en las reglas de 2.1, no en
  la ruta.
- **Nunca se activa en la live ni desde Calamares.** En v1.x, solo a
  pedido. Pasará a venir activado de fábrica solo si las mediciones lo
  justifican.

### 2.3 Ejecutables optimizados (solo v2, con condiciones)

El modelo de referencia es el cambio de Fedora 42 ("Optimized Binaries
for the AMD64 Architecture v2"). El ejecutable de `/usr/bin` se cambia
por un enlace a un pequeño lanzador, que mira el procesador y ejecuta la
variante que corresponde, o la genérica.

En Pulso tiene **tres problemas** que lo limitan:

1. **Choca con los paquetes de Void.** Cambiar `/usr/bin/programa`
   exige reemplazar el paquete de Void, y eso es justo lo que 2.2 prohíbe.
   **Conclusión:** solo para software que Pulso **ya compila y publica él
   mismo**. Hoy no hay ninguno en C/C++ que lo justifique.
2. **Hay programas que no soportan que su binario esté en otro lugar.**
   Los que buscan sus datos junto al ejecutable (`/proc/self/exe`,
   `argv[0]`, `applicationDirPath` de Qt), los que se vuelven a ejecutar
   a sí mismos, y los que dependen del nombre del proceso (`pgrep`,
   `StartupWMClass` de los `.desktop`). Cada variante necesita una
   **prueba funcional propia**.
3. **Ganancia pequeña.** Fedora mide entre −5 % y +10 %, y sin diferencia
   en la mayoría del código.

Reglas que se mantienen si algún día se usa:

- **Ningún punto de entrada llama directamente a una variante `v3`/`v4`**
  (`.desktop`, menús, asociaciones de archivos, activación por D-Bus,
  servicios runit, procesos auxiliares): todo pasa por el lanzador.
- **Siempre genéricos:** ejecutables con privilegios (`setuid`, `setgid`,
  capacidades, lo que se lanza con `pkexec`), `xbps`, `runit`, `dracut`,
  GRUB, el initramfs, las herramientas de recuperación y todo
  `pulso-tools`.
- **Rust y Go** sí tienen mecanismos sencillos: `RUSTFLAGS="-C
  target-cpu=x86-64-v3"` y `GOAMD64=v3`. Pero producen ejecutables, así
  que caen en esta misma sección.

### 2.4 Compilación selectiva en `xbps-src`

- **No** cambiar `XBPS_CFLAGS`/`XBPS_CXXFLAGS` para todo el árbol en
  `etc/conf`: contaminaría las dependencias.
- Compilar los `-hwcaps-v3` en un **segundo paso** de la misma plantilla
  de Void: se compila la genérica, se compila otra vez con
  `-march=x86-64-v3 -mtune=generic -O2 -pipe` (nunca `-march=native`) y
  se instalan **solo** las bibliotecas resultantes en
  `usr/lib/glibc-hwcaps/x86-64-v3/` de un subpaquete con
  `noshlibprovides=yes`. Esto se hace con una opción por plantilla
  (`build_options`, por ejemplo `pulso_v3`), en el *overlay* de
  plantillas de Pulso, nunca a mano.
- La CI comprueba que la genérica **no** contiene instrucciones v3. Por
  ejemplo, que el paquete genérico sea idéntico byte a byte con y sin la
  opción, o con un desensamblado buscando instrucciones AVX2 fuera de
  `glibc-hwcaps/`.
- Empezar solo con bibliotecas en C/C++.

### 2.5 Kernel optimizado: pospuesto a v2

- No en v1 ni en v1.x. Un kernel más multiplica las pruebas con NVIDIA
  (`nvidia`, `nvidia580`, `nvidia470`), DKMS, los ganchos de
  `/etc/kernel.d/`, dracut y la vuelta atrás de GRUB. El plan v1 ya
  descartó el kernel propio (#45).
- Solo se evaluará en v2, con mediciones reproducibles contra el kernel
  de Void con `preempt=full`.
- Si algún día se ofrece, el kernel genérico sigue instalado y como
  predeterminado.

## 3. Detección segura

No basta con el nombre del procesador ni con `/proc/cpuinfo`. Lo que
importa es si las instrucciones son **utilizables**: el sistema operativo
tiene que haber activado el estado de los registros AVX en `XCR0`, la
BIOS o el kernel pueden apagarlas, y en una máquina virtual cuenta el
procesador que expone el hipervisor. Hoy Lázaro mira `/proc/cpuinfo`
(`lazaro-afinador`, función `nivel_x86`) porque musl no tiene
`glibc-hwcaps`. En Pulso se pregunta al propio cargador:

1. Ejecutar `/lib64/ld-linux-x86-64.so.2 --help` (ruta fija por la ABI de
   x86-64) con `LC_ALL=C`, y leer los niveles marcados
   `supported, searched`.
2. Guardar `--list-diagnostics` en el registro de `pulso-diag`, sabiendo
   que sus campos cambian entre versiones de glibc.
3. En un lanzador compilado (si algún día hace falta, sección 2.3), usar
   `__builtin_cpu_supports("x86-64-v3")` de GCC 12 o posterior, que
   también comprueba `XCR0`.
4. **Falla segura:** si algo falla o el formato no se reconoce, la
   respuesta es `x86-64-v1`.

## 4. Política de rendimiento y medición

El nivel de instrucciones no garantiza ganancia. Los datos públicos más
serios piden prudencia. El cambio de Fedora 42 midió, en general, entre
−5 % y +10 %, y sin diferencia en la mayoría del código; lo califica
como "poco convincente" y prevé abandonarlo si no compensa. Además,
FESCo **rechazó para Fedora 45** compilar todo para v3 por falta de datos.

- **Regla de admisión:** ningún paquete entra en Pulso Performance sin
  mediciones reproducibles **de ese programa**, en el uso real del
  escritorio. No hay un porcentaje universal.
- **Mediciones obligatorias:** tiempo, **energía por tarea**, temperatura
  y frecuencia (en portátiles, y con AVX-512), y **espacio en disco** (la
  copia duplica la biblioteca).
- **No son candidatas** (ya eligen su código en tiempo de ejecución):
  la propia glibc, OpenSSL, FFmpeg, dav1d, x264, libjpeg-turbo, pixman,
  libwebp, Mesa (llvmpipe genera su código al vuelo) y los navegadores.
- **Candidatas a medir primero:** la biblioteca del intérprete de Python
  (`libpython3.x`), compresión sin selección propia (`lz4`, `liblzma`,
  `zstd` en sus partes sin selección), `sqlite`, `libxml2` y las
  bibliotecas centrales de Qt6 y GTK que no tienen selección propia en
  sus partes más usadas.

## 5. Hoja de ruta y qué dejar listo desde v1

### Qué dejar listo desde hoy (v1, sin costo)

1. **Estructura del repositorio** decidida en la fase 1: **una Release de
   GitHub por repositorio**, porque una Release no tiene carpetas y el
   índice se llama siempre `x86_64-repodata`. `repo` es el principal
   (`pulso-base`, `pulso-tools`, `pulso-calamares`, `nvidia470`…) y, más
   adelante, `repo-performance`, con su propio archivo
   `/etc/xbps.d/10-pulso-performance.conf`.
2. **Convención de nombres reservada:** `<paquete>-hwcaps-v3` y
   `<paquete>-hwcaps-v4`.
3. **Detección y registro** del nivel (sección 3) en `pulso-hwprofile` y
   `pulso-diag`, sin instalar nada optimizado.
4. **Hueco en `pulso-updater`** para el paso "quitar `-hwcaps`
   desfasados" (sección 2.1, regla 1). En v1 no hace nada, pero la
   secuencia del actualizador ya lo contempla.

### Evolución por etapas

| Etapa | Alcance | Pruebas |
|---|---|---|
| **Pulso v1 (base universal)** | 100 % `x86-64` genérico. Instalador, NVIDIA, Plasma/XFCE/LXQt, `pulso-updater`, recuperación. | Hardware antiguo y moderno. |
| **Pulso v1.x (bibliotecas v3)** | Repositorio Pulso Performance opcional, solo con bibliotecas `-hwcaps-v3` que pasaron la regla de admisión. | En CI con QEMU: `-cpu Haswell` (v3), `-cpu Nehalem` (v2) y `-cpu qemu64` (v1). QEMU emula AVX/AVX2 desde la versión 7.2, sin hardware especial. Portabilidad: el mismo disco instalado en v3 arranca y funciona con v2 y v1. Actualización con un `-hwcaps` desfasado: se quita solo y nada se rompe. `ld.so --glibc-hwcaps-mask` para forzar la genérica. Mediciones de tiempo, energía y temperatura (por ejemplo, en un Ryzen 9 5900X/Zen 3 y en un Haswell). |
| **Pulso v2 (v4, ejecutables y kernel, si se justifican)** | Bibliotecas `-hwcaps-v4` selectivas; ejecutables solo de software propio (2.3); evaluación del kernel. | AVX-512 **no** se emula en QEMU: hace falta hardware real (Zen 4, Xeon/Ice Lake). El Ryzen 9 5900X (Zen 3) no tiene AVX-512. Los ejecutores de GitHub cambian de procesador entre ejecuciones: no sirven para v4. |

## 6. Fuentes

- Plantillas y ganchos de `void-packages` (17-12-2026): `glibc` 2.41,
  `etc/defaults.conf` (`XBPS_CFLAGS="-O2 -pipe"`),
  `common/cross-profiles/x86_64.sh` (`-mtune=generic`),
  `common/hooks/post-install/98-shlib-provides.sh` (`noshlibprovides`).
- Código de xbps: `lib/rpool.c` (primer repositorio gana) y
  `data/xbps.d.5` (`bestmatching`).
- [Fedora: Optimized Binaries for the AMD64 Architecture (v2)](https://www.fedoraproject.org/wiki/Changes/Optimized_Binaries_for_the_AMD64_Architecture_v2)
  y [Fedora: Build x86-64-v3 Packages](https://fedoraproject.org/wiki/Changes/Build_x86-64-v3_Packages).
- [Phoronix: compilar para x86-64-v3 queda para Fedora 46 como pronto](https://www.phoronix.com/news/Fedora-x86-64-v3-Delayed-F46).
- [Problema de QEMU sobre AVX en TCG](https://gitlab.com/qemu-project/qemu/-/issues/164)
  (resuelto en la versión 7.2).

## 7. Cambios respecto al documento original

| # | Original | Cambio | Por qué |
|---|---|---|---|
| 1 | Tabla de niveles con "Haswell y posteriores" | Agregados los procesadores **solo v1** (Core 2, K8/K10, Atom viejos) y la advertencia de que muchos Pentium, Celeron y Atom **posteriores a Haswell son v2**. `OSFXSR` y `SCE` en v1. | Son justo los equipos del público de Pulso y Lázaro. Refuerza que la base universal es v1, igual que Void. |
| 2 | `glibc-hwcaps` "carga automáticamente" | **Alcance real:** no llega a lo que se carga por ruta absoluta (complementos de Qt, KDE, GStreamer, PipeWire, Mesa, Python). | Acorta la lista de candidatas y evita prometer ganancias que no van a llegar. |
| 3 | Contrato de ABI | Agregada la regla de **misma versión exacta** y el mecanismo: `pulso-updater` quita los `-hwcaps` desfasados antes de actualizar, sin `depends` exacto. | Una copia vieja se carga en lugar de la nueva y rompe programas **solo en equipos v3**. Un `depends` exacto bloquearía todas las actualizaciones. |
| 4 | (no estaba) | `noshlibprovides=yes`, `abidiff` (está en Void) y `ldconfig`. | Detalles de `xbps-src` y de glibc que harían fallar el empaquetado. |
| 5 | Pulso Performance "sin reemplazar" paquetes | Explícito: **nunca** el mismo nombre que un paquete de Void, y por qué. | Con `00-pulso.conf` primero y `bestmatching=false`, un reemplazo desfasado esconde las actualizaciones de seguridad de Void. |
| 6 | Variantes paralelas con lanzador como 2.ª prioridad para v1.x | Pasan a **v2 y solo para software que Pulso ya compila**. | Cambiar `/usr/bin` choca con la regla 5; algunos programas se rompen si su binario está en otro lugar; la ganancia medida por Fedora es pequeña. Se citó el cambio real de Fedora 42, que usa justamente un lanzador. |
| 7 | Rust y Go "requieren mecanismos propios" | Concretado: `RUSTFLAGS="-C target-cpu=x86-64-v3"` y `GOAMD64=v3`. | Son sencillos, pero producen ejecutables: caen en la sección 2.3. |
| 8 | `build_options` por paquete | Mecanismo concreto: segundo paso de compilación, subpaquete `-hwcaps-v3`, y prueba en la CI de que la genérica no cambia. | Garantiza que la base universal no se contamina. |
| 9 | Detección con `ld.so` | Ruta fija por la ABI (`/lib64/ld-linux-x86-64.so.2`), `__builtin_cpu_supports` para lanzadores, y nota de que Lázaro hoy usa `/proc/cpuinfo`. | Precisión de implementación. |
| 10 | Política de medición | Agregados los datos de Fedora (−5 % a +10 %, rechazo para F45), la lista de lo que **no** es candidato y la de candidatas a medir, y el espacio en disco como medida. | Expectativas realistas desde el diseño. |
| 11 | Repositorio "por arquitectura" (`…/repo/x86_64/`) | Dos Releases, `repo` y `repo-performance`; la arquitectura ya va en `x86_64-repodata`; nombres `-hwcaps-v3` reservados; hueco en `pulso-updater`. | En xbps la ruta no distingue arquitecturas. |
| 12 | Pruebas de v1.x | QEMU con `-cpu Haswell`, `Nehalem` y `qemu64` en CI (AVX2 emulado desde QEMU 7.2); AVX-512 no se emula; los ejecutores de GitHub no sirven para v4; prueba de `-hwcaps` desfasado. | Pruebas concretas y posibles con lo que ya hay. |
| 13 | (no estaba) | Activación solo a pedido en `pulso-tuning`, con deshacer; nunca en la live ni en Calamares. | Reversible y sin riesgo para la instalación. |
