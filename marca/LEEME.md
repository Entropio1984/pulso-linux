# Marca de Pulso Linux

Archivos del kit de marca (pulso-linux-brand-kit-v2, versión 2.0.0, del
19-12-2026) que el repositorio usa. Julián confirmó el 20-12-2026 que los
archivos del kit se pueden publicar en este repositorio.

| Archivo | Origen | Qué se le hizo |
|---|---|---|
| `srcpkgs/pulso-plymouth/files/isotipo.png` | `logos/native_2k/pulso-symbol-standalone-2048x2048.png` (sha256 `8af875ab…234b63`) | Recortado a lo que se ve (alfa > 20: 1774x970) y reducido a 1120 px de ancho (Lanczos). Sin redibujar ni recolorear. |
| `srcpkgs/pulso-artwork/files/fondos/pulso.jpg` | `wallpapers/native_2k/pulso-wallpaper-master-2720x1530.jpg` | Nada |
| `srcpkgs/pulso-artwork/files/fondos/pulso-minimal.jpg` | `wallpapers/native_2k/pulso-wallpaper-minimal-2720x1530.jpg` | Nada |
| `srcpkgs/pulso-artwork/files/fondos/login.jpg` | `screens/login/fhd_1920x1080/pulso-login-1920x1080.jpg` | Nada |
| `srcpkgs/pulso-artwork/files/hicolor/` | `icons/hicolor/` | Nada. Van el logo (`pulso-linux`) y el del menú (`start-here-pulso`) |
| `srcpkgs/pulso-grub/files/fondo.png` | `screens/grub/fhd_1920x1080/pulso-grub-1920x1080.png` (sha256 `b7ef5205…1f4cee`) | Nada. El paquete lo pasa a JPG, que GRUB abre más rápido |
| `srcpkgs/pulso-grub/files/logo.png` | `logos/native_2k/pulso-logo-horizontal-white-transparent-2720x1530.png` (sha256 `168b071a…6cfced89`) | Recortado a lo que se ve (alfa > 20) y reducido a 620x145 |

El isotipo es el de la pantalla de arranque: `generar.py`, en la misma
carpeta, dibuja la animación encima de él al compilar el paquete. Va a
560 px de ancho en una pantalla de 1080 líneas; con 1120 px alcanza para
una 4K sin agrandarlo.

## Colores y tipografías del kit

| Qué | Valor | Dónde se usa |
|---|---|---|
| Azul noche | `#070B1A` | Fondos: barra, ventanas, pantalla de arranque |
| Azul eléctrico | `#2563EB` | Lo seleccionado y los botones |
| Cian | `#00D4FF` | Realces y comienzo del degradado |
| Violeta | `#7C3AED` | Final del degradado |
| Títulos | Exo 2 | Instalador y piezas gráficas |
| Texto | Inter | Todo el escritorio |

El logo no se redibuja, no se deforma ni se le cambian los colores. El
tema del escritorio sale de `srcpkgs/pulso-artwork/files/tema.py`; la
pantalla de arranque y el menú de GRUB, del `generar.py` de
`srcpkgs/pulso-plymouth/files/` y de `srcpkgs/pulso-grub/files/`. SDDM
anotará acá lo que use.
