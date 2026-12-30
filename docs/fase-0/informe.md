# Informe de la fase 0, primera parte: pasa / no pasa

- **Fecha:** 20-12-2026.
- **Evidencia:** corrida
  [50561179272](https://github.com/Entropio1984/pulso-linux/actions/runs/50561179272)
  de la CI (commit `bc8cc89`), y la corrida
  [50563347049](https://github.com/Entropio1984/pulso-linux/actions/runs/50563347049)
  para el initrd. Cada trabajo deja su resumen en la pestaña *Summary*.
- **Alcance:** lo que se prueba en la CI sin instalar en un disco. La
  instalación en QEMU (segunda parte) y la GT 740 quedan para el
  siguiente PR. Ya están hechas: [segunda
  parte](informe-segunda-parte.md) y [cierre](README.md#cierre-29-12-2026).

## Resultado

| # | Prueba | Resultado | En una línea |
|---|---|---|---|
| F0-1 | `void-mklive` en la CI y arranque en QEMU | ✅ pasa | void-mklive tarda de 7 a 15 min; con BIOS y con UEFI llega a `login:` en 21 y 25 s (con KVM) y LightDM entra solo a XFCE |
| F0-2, 1.ª parte | Calamares 3.4.3 con `xbps-src` | ✅ pasa | Compila en unos 7 min, se instala con las dependencias de Void, arranca sin pantalla y trae los módulos de la secuencia 1.1 |
| F0-8 | Orden de repositorios | ✅ pasa | `00-pulso.conf` gana; con otro nombre, o con `bestmatching=true`, gana Void |
| F0-9 | `nvidia470` de Pulso | ✅ pasa | Reemplaza los 6 paquetes de Void, con `-libs-32bit`; DKMS compila los 4 módulos con 6.12, 6.18 y 7.3 |
| F0-10 | ABI de Xorg | ✅ pasa | El Xorg 21.1.26 de Void carga `nvidia_drv.so` de la 470 y de la 580 |
| F0-13 | `noextract` | ✅ pasa | Los idiomas de Pulso se extraen y el resto no; la excepción en `11-*.conf` funciona con `xbps-install -f` |
| F0-15 | Tamaño de la Ligera | ❌ no pasa | 2.398 MiB con XFCE, LXQt, LibreOffice y Firefox: 350 MiB sobre el límite de 2 GiB |

![Cargador con BIOS (ISOLINUX) y con UEFI (GRUB), y el escritorio XFCE de la live](capturas-qemu.jpg)

## 1. El `nvidia470` de Pulso sí hace falta (F0-9)

- El de Void (`470.256.02_2`) compila con 6.12 y **falla con 6.18 y con
  7.3**. El de Pulso (`revision=100` y los parches 06 a 20 y 22 de
  Lázaro) compila con los tres, en unos 50 s cada uno, con el `vermagic`
  de cada kernel. (El parche 21 entró después de probar en la GT 740:
  sección 15 del plan.)
- El paso del de Void al de Pulso es una actualización común: en cuanto
  aparece `00-pulso.conf`, `xbps-install -u` cambia los 6 paquetes sin
  choques. `-libs-32bit` sale de `multilib/nonfree` de Pulso y sus
  dependencias de 32 bits, de Void. El disparador de DKMS de Void
  recompila para los tres kernels durante la actualización.
- **IBT:** el blob no cumple con las protecciones del kernel. Con 6.12,
  objtool da 63.696 avisos: 31.197 por falta de `ENDBR` (IBT) y el resto
  por retornos que se saltan la mitigación de Retbleed. Con 6.18 y 7.3
  da cero porque el parche 20 de Lázaro apaga objtool en los objetos del
  blob, no porque esté limpio. Entonces: con `nvidia470` y un procesador
  con IBT, `ibt=off` con cualquier kernel (ya está en el plan), y el
  manual tiene que avisar que el controlador queda fuera de la
  mitigación de Retbleed.

## 2. Xorg acepta los dos controladores (F0-10)

`xorg-server` 21.1.26 provee `xserver-abi-video-25_1`, el máximo que
admiten la 470 y la 580. Los dos cargan sin error de ABI ("NVIDIA
dlloader X Driver 470.256.02" y "580.196.11"). La prueba queda en la CI
para cada actualización de Xorg.

## 3. La Ligera no cabe en 2 GiB (F0-15)

La ISO de prueba lleva lo que el plan pone en la Ligera: XFCE y LXQt,
Firefox, LibreOffice, impresión, los dos kernels y las dependencias de
Calamares.

- **ISO de 2.398 MiB** = SquashFS de 2.111 + initrd de 235 + unos 52 de
  cargadores y memtest. La raíz sin comprimir ocupa 4.300 MiB (809
  paquetes).
- xz en lugar de zstd ahorra solo 81 MiB, tarda casi el doble y la live
  descomprime más lento: no conviene.
- **El initrd de la live pesa 235 MiB.** void-mklive lo genera con
  `dracut -N` (sin hostonly), que mete todos los controladores de red y
  de video con su firmware, y la live no arranca por red. Lo que más
  pesa adentro es el firmware de nouveau (`usr/lib/firmware/nvidia`,
  106 MiB) y el de amdgpu (26 MiB). Medido con la misma raíz: sin los
  módulos de red queda en 200 MiB, y sin red ni nouveau, en 95 MiB.
- Void ya comprime el firmware con zstd: ni la SquashFS ni el initrd lo
  achican más, y lo que se quita se ahorra casi entero.

Qué se puede recortar (MiB que se ahorran en la ISO; el del initrd está
medido, los demás son estimaciones):

| Recorte | Ahorro | Costo |
|---|---:|---|
| Initrd de la live sin red y sin nouveau (nouveau carga después, desde la raíz) | 140 | Con NVIDIA, la live enciende la pantalla un poco más tarde |
| Firmware de servidores con `noextract`: `mellanox` (103 MiB), los conmutadores de `mrvl` (79 MiB con el wifi de Marvell, que se queda), `qed`, `cxgb4`, `bnx2x` | ~180 | Ninguno en un escritorio |
| `atril` por un visor de PDF sin WebKit: `libwebkit2gtk41` (122 MiB) y `mathjax2` (47 MiB) solo los pide él | ~80 | Otro visor de PDF |
| **LibreOffice fuera de la Ligera**, como en Lázaro: se descarga al marcarlo en el instalador | 435 | Sin oficina si se instala sin internet |
| Java fuera (`openjdk11-jre` lo traen `rhino` y `hsqldb1.8.0`, que pide `libreoffice-common`) con `ignorepkg` | ~80 | LibreOffice Base y algunos asistentes piden Java |
| Kernel de respaldo (`linux-lts`) fuera de la ISO | 89 | Se baja con la primera actualización |

El Java ya está dentro de los 435 MiB de LibreOffice: su recorte sirve
para la Completa y para los equipos instalados, donde LibreOffice lo
arrastra igual. Además, `libicu78` (38 MiB) convive con `libicu79` porque
Void todavía no recompiló todo contra ICU 79; se va solo.

Había dos caminos y **Julián eligió el primero** (20-12-2026); la fase 1,
que construye la Ligera de verdad, lo aplica:

- **Elegido: LibreOffice fuera de la Ligera**, como ya hace Lázaro
  (lo sacó al llegar a 2.097 MB), más los tres recortes sin costo. La
  Ligera queda en unos 1.560 MiB, con casi 500 MiB de margen para
  Calamares, las herramientas de Pulso, Plymouth y lo que crezca Void.
- **Descartado, LibreOffice dentro:** los tres recortes sin costo, Java
  fuera y el kernel de respaldo fuera dejan la Ligera en unos 1.830 MiB,
  con un margen de 220 MiB que Void se irá comiendo.

## 4. Lo que la live dice para el instalador (notas 1.1 y 1.4)

- **La live no trae `/boot/grub`**, así que el gancho `50-grub` no corre
  `grub-mkconfig` dentro del `chroot` antes del módulo `bootloader`.
  Ganchos que trae: `20-initramfs`, `50-bootsize`, `50-efibootmgr` y
  `50-grub` (sin `10-dkms`, porque la live no lleva DKMS).
- **Grupos de `users.conf`:** existen `wheel`, `audio`, `video`, `input`,
  `optical`, `storage`, `scanner`, `lp` y `network`. **`bluetooth` no
  existe** en Void sin `bluez`: `users.conf` no puede exigirlo.
- Memoria: con XFCE abierto la live usa unos 440 MiB de 2 GiB. zram queda
  en 491 MiB (el 25 % que trae zramen de fábrica; el plan pide 50 % en el
  sistema instalado).
- Repositorios: la live solo tiene los de fábrica en `/usr/share/xbps.d`;
  `/etc/xbps.d` está vacío.

## 5. Lo que se aprendió de la CI

- **`void-packages` fijado.** `xbps-src` exige que cada dependencia tenga
  al menos la versión de su plantilla. Con el `master` de
  `void-packages` el 19-12-2026 (KDE Gear 26.12 recién entrado y todavía
  sin compilar en el repositorio binario) intentó compilar `kpmcore`
  desde el código. La CI usa una revisión fija (`VOID_PACKAGES_REV` en
  `config.env`). En la fase 1 hace falta una tarea que la adelante sola
  cuando el repositorio binario la alcanza.
- Los artefactos de la CI no se pueden bajar desde el entorno de trabajo
  de Claude: lo que hace falta para decidir se escribe también en el
  registro de cada trabajo (resúmenes, capturas en base64).
- Tiempos: Calamares, 7 min con `xbps-src`; `nvidia470`, 3 min más 50 s
  por kernel; ISO, 7 a 15 min; arranque en QEMU, 2 min por firmware.

## 6. Cambios que salen de aquí

| Dónde | Cambio |
|---|---|
| Plan, #62 y fase 1 | Presupuesto de la Ligera con los recortes de la sección 3 y LibreOffice fuera (decisión de Julián) |
| Plan, fase 1 | Initrd de la live con su propia configuración de dracut (sin red ni nouveau); medir de nuevo con Plymouth (F0-16), que quiere el controlador de video en el initrd |
| Plan, Kepler | `ibt=off` con `nvidia470` en procesadores con IBT, con cualquier kernel; aviso de Retbleed en el manual |
| Notas 1.1 | `users.conf` sin `bluetooth` obligatorio |
| CI, fase 1 | Tarea que adelante `VOID_PACKAGES_REV` cuando el repositorio binario la alcanza |

## Pendiente de la fase 0

- **Siguiente PR (instalación en QEMU):** F0-2 completa (`unpackfs` y un
  `--post-copia` de prueba), F0-3 `machine-id`, F0-4 `resolv.conf`, F0-5
  progreso, F0-6 ganchos en el `chroot`, F0-7 candado y `pkexec`, F0-11
  GRUB en ext4 y ext4 + LUKS, F0-12 particionado manual y F0-16
  Plymouth.
- **Julián:** F0-14, la GT 740 real con la ISO de prueba y el
  `nvidia470` de Pulso.
