# Prueba de instalación de la fase 0 (segunda parte)

Instala Pulso con Calamares en un disco de prueba y lo arranca en QEMU,
con BIOS y con UEFI, en dos esquemas: ext4 y ext4 + LUKS. Lo corre el
trabajo `instalacion` de `.github/workflows/fase0.yml`.

## Cómo va

1. **`instalar.sh`** (en el contenedor de Void, como root). Monta la raíz
   de la ISO de la fase 0 en `/run/rootfsbase`, como la ve Calamares en
   la live, crea un disco de 16 GiB en un loop y corre Calamares en una
   pantalla virtual (Xvfb), con una captura cada 2 segundos. Una
   "persona" (`xdotool`) aprieta "Siguiente" y después "Instalar". Al
   final abre el disco desde afuera y revisa lo que quedó.
2. **Calamares** (`calamares/`) sigue la secuencia de las notas (1.1):
   muestra las pantallas de idioma, teclado y usuario, ya llenas con sus
   `.conf`, instala y termina en la pantalla final (`finished`, sin
   reiniciar), que es la que deja a `quit-at-end` cerrar Calamares. Tiene
   dos módulos que solo existen acá:
   - `partition` (el de `calamares/modulos/`, no el de Calamares) hace
     lo que haría la pantalla de particionado con "borrar el disco" (GPT
     con partición BIOS boot y EFI, para que el mismo disco arranque con
     los dos firmwares). Lleva el nombre del módulo de Calamares porque
     `bootloader` lo exige antes que él en la secuencia.
   - `pulsoextras` es el prototipo del módulo de Pulso: llama a la
     `--post-copia` y convierte sus líneas `PULSO-PROGRESO` en la barra.
3. **La `--post-copia` de prueba**: `post-copia-anfitrion.sh` (afuera:
   esquema del disco y `resolv.conf`) y `destino/post-copia.sh` (en el
   chroot: restos de la live, machine-id, idioma, Plymouth, dracut, un
   módulo DKMS que tarda a propósito, GRUB). `resolv.sh` y `esquema.sh`
   son las partes que también prueban F0-4 y F0-12 por separado.
4. **`qemu-instalado.py`** (en el runner) arranca el disco: primero UEFI,
   después BIOS. En cada firmware, el agente del sistema instalado
   (`destino/agente.sh`) hace cuatro arranques: kernel principal, kernel
   de respaldo una sola vez (`grub-reboot`), vuelta al principal y otra
   vez el respaldo. Con LUKS,
   el programa escribe la clave por el teclado (lleva ñ y @, con las
   posiciones del teclado latinoamericano) cuando ve el campo del tema de
   Plymouth. También saca capturas seguidas de Plymouth a LightDM, para
   ver si se asoma la consola de texto. Plymouth se cierra de dos formas
   (notas 2.5): en los arranques 1 y 2 al final de la etapa 1 de runit,
   en el 3 y el 4 lo cierra LightDM; así cada forma se ve con los dos
   kernels. Pasa si alguna forma deja ver LightDM sin la consola en BIOS
   y en UEFI; cuál conviene se decide en el informe, con varias corridas.

## Cuando un arranque se traba

El initramfs (módulo de dracut `destino/dracut/99pulsoprueba`) y la
etapa 1 de runit (`destino/etapa1-diag-*.sh`) escriben marcas `DIAG` en
la consola serie: cuándo empieza el initramfs, cuándo encuentra y monta
la raíz, cuándo empieza y termina la etapa 1. Si no avanzan, cada 20 o
30 s mandan la lista de procesos con dónde espera cada uno en el kernel
(`wchan`). `qemu-instalado.py` las copia al registro, y si un arranque no
llega al agente en 7 minutos, también las últimas líneas de la consola
serie. Nada de esto existe en una instalación de verdad.

Para probar de nuevo solo la instalación sin compilar todo, el flujo de
trabajo se puede lanzar a mano (`workflow_dispatch`) con `reusar` (el
número de una corrida cuya ISO y cuyo `pulso-calamares` sigan
disponibles) y `esquemas` (por ejemplo `["luks"]`).

## Qué no es como en una instalación de verdad

- Calamares muestra solo las pantallas de idioma, teclado y usuario, y
  nadie cambia nada en ellas: quedan los valores de sus `.conf`. No se
  pueden saltar: un módulo con pantalla la agrega a la secuencia aunque
  esté en `exec`, y lo que hace al entrar y al salir (zona horaria,
  idioma y usuario en Global Storage) solo pasa si se muestra. El usuario
  de la prueba no tiene contraseña.
- `grub-install` va con `--no-nvram` (no se tocan las variables EFI del
  runner); el arranque UEFI usa el respaldo `EFI/BOOT/BOOTX64.EFI`.
- dracut `hostonly` mira el runner, no la máquina de QEMU: se agregan a
  mano los controladores de video y de disco de QEMU
  (`90-prueba-qemu.conf`).
- El tema de Plymouth (`plymouth/`) es la vista previa aprobada (isotipo
  con la luz que corre por la línea, destello y onda; pedido de la clave
  con candado y puntos) llevada a capas: `generar.py` las dibuja desde
  `marca/isotipo.png` y completa `pulso-prueba.script`. Pesa 1,6 MB (31
  cuadros de la luz). Para probarlo sin QEMU: Plymouth con el
  renderizador X11 en Xvfb (`plymouthd --no-daemon
  --kernel-command-line="splash plymouth.ignore-serial-consoles"`,
  `plymouth show-splash`, `plymouth ask-for-password`). El tema definitivo
  (y bajar su memoria) es de la fase 1.
- elogind y polkitd no tienen servicio de runit en el sistema instalado:
  los arranca D-Bus (`post-copia.sh`, 9b). Con los dos caminos, la copia
  de runit quedaba reintentando cada segundo.
