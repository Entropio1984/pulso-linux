# Fase 0: pruebas de viabilidad

Objetivo y lista completa: [plan](../plan-pulso-linux.md), sección 3, y
[notas de la fase 0](../notas-fase-0.md), sección 4. Esta página dice qué
prueba cada pieza del repositorio y cómo correrla. Los resultados están
en el [informe de la primera parte](informe.md) y en el [de la
segunda](informe-segunda-parte.md).

## Qué corre en la CI (`.github/workflows/ci.yml`)

| Prueba | Trabajo de la CI | Script | Qué comprueba |
|---|---|---|---|
| F0-2, 1.ª parte | `paquetes` y `calamares` | `ci/xbps-src.sh pulso-calamares`, `pruebas/fase0/f0-2-calamares.sh` | Calamares 3.4.3 compila con `xbps-src`, se instala en un Void limpio, enlaza sus bibliotecas, arranca sin pantalla y trae los módulos de la secuencia de las notas (1.1). |
| F0-8 | `xbps` | `pruebas/fase0/f0-8-orden-repos.sh` | `00-pulso.conf` gana con los repositorios de Void en `/usr/share/xbps.d` y también copiados a `/etc/xbps.d`; con otro nombre pierde; `bestmatching=true` elige la versión más alta. |
| F0-9 | `paquetes` y `nvidia470` | `ci/xbps-src.sh nvidia470`, `pruebas/fase0/f0-9-nvidia470.sh` | El `nvidia470` de Pulso (parches de Lázaro, `revision` de 100 en adelante) se elige en una instalación nueva y reemplaza al de Void, con `-libs-32bit`. DKMS para cada kernel de `NVIDIA470_KERNELS`, con `nvidia-drm.modeset=1` de fábrica. |
| F0-10 | `nvidia470` | `pruebas/fase0/xorg-abi.sh` | El Xorg de Void carga `nvidia_drv.so` de la 470 y de la 580 sin error de ABI. |
| F0-13 | `xbps` | `pruebas/fase0/f0-13-noextract.sh` | `noextract` con excepciones de idioma, qué ven `xbps-query` y `xbps-pkgdb`, y que el orden de los archivos importa. |
| F0-4, F0-7, F0-12 | `xbps` | `f0-4-resolv.sh`, `f0-7-candado.sh`, `f0-12-esquemas.sh` | `resolv.conf` vuelve igual en todos los finales; el candado no cruza `pkexec` ni traba a un hijo; la `--post-copia` reconoce los esquemas de disco y rechaza los que Pulso no instala. |

Las demás ya no corren, porque una de la [fase 1](../notas-fase-1.md)
(sección 8) las reemplaza. Lo que usaban está en la historia del
repositorio, hasta el PR 10.

| Prueba | Qué miraba | Ahora |
|---|---|---|
| F0-1 | la ISO arranca en BIOS y UEFI | F1-7 |
| F0-15 | cuánto pesa la ISO | F1-6 |
| F0-2, 2.ª parte | Calamares instala, con una pantalla de particiones simulada | F1-10, con la de verdad |
| F0-3 | dos instalaciones no quedan con el mismo `machine-id` | F1-10 |
| F0-5 | la barra del instalador avanza mientras tarda | F1-10, en sus capturas |
| F0-6 | los ganchos del kernel no corren antes de tiempo en el disco nuevo | no hace falta: `--post-copia` arma el initramfs y el menú sin ellos |
| F0-11 | otro kernel por una sola vez, y volver al de siempre | F1-10, con ext4 y con LUKS |
| F0-16 | la pantalla de arranque | F1-9, dentro de F1-10 |

## Cierre (29-12-2026)

Las 16 pruebas están hechas y 15 pasan. La otra es F0-15: la Ligera se
pasa de 2 GiB. Los recortes ya están decididos ([informe](informe.md),
sección 3) y se aplican en la fase 1.

F0-14 no corre en la CI: la hizo Julián en su equipo (GT 740, BIOS,
Ventoy, HDMI) con la ISO de [`iso/gt740`](../../iso/gt740/LEEME.md).

| Qué pedía | Qué pasó |
|---|---|
| NVIDIA dibuja el escritorio a la resolución del monitor | XFCE a 2560x1440 y 59,95 Hz con `linux-lts` 6.12.123 y `nvidia470`, sin agregar nada al arranque |
| Si nadie confirma la imagen, vuelve solo al modo seguro | A los 2 minutos quitó los módulos de NVIDIA y abrió XFCE otra vez con `vesa`, a 1280x1024 |

Queda para la fase 2, cuando el instalador ponga el controlador: ver el
OpenGL de NVIDIA en ese equipo. La foto salió antes de que apareciera esa
línea del informe.

## Repetir solo la instalación

Para no compilar todo otra vez, el flujo se puede lanzar a mano
(`workflow_dispatch`) con `reusar` = el número de una corrida de los
últimos 7 días, que es lo que dura su ISO Ligera. Corre solo el trabajo
`instalacion`, con las pruebas de la rama.

## Correr una prueba a mano

Con Docker y el repositorio en el directorio actual:

```sh
ci/en-void.sh sh -c 'sh ci/preparar-void.sh bash && bash pruebas/fase0/f0-8-orden-repos.sh'
```

Los resultados quedan en `salida/pruebas/<prueba>/resultado.txt`.
