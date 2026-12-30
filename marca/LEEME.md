# Marca de Pulso Linux

Archivos del kit de marca (pulso-linux-brand-kit-v2, versión 2.0.0, del
19-12-2026) que el repositorio usa. Julián confirmó el 20-12-2026 que los
archivos del kit se pueden publicar en este repositorio.

| Archivo | Origen | Qué se le hizo |
|---|---|---|
| `isotipo.png` | `logos/native_2k/pulso-symbol-standalone-2048x2048.png` (sha256 `8af875ab…234b63`) | Recortado a lo que se ve (alfa > 20: 1774x970) y reducido a 1120 px de ancho (Lanczos). Sin redibujar ni recolorear. |
| `srcpkgs/pulso-artwork/files/fondos/pulso.jpg` | `wallpapers/native_2k/pulso-wallpaper-master-2720x1530.jpg` | Nada |
| `srcpkgs/pulso-artwork/files/fondos/pulso-minimal.jpg` | `wallpapers/native_2k/pulso-wallpaper-minimal-2720x1530.jpg` | Nada |
| `srcpkgs/pulso-artwork/files/fondos/login.jpg` | `screens/login/fhd_1920x1080/pulso-login-1920x1080.jpg` | Nada |
| `srcpkgs/pulso-artwork/files/hicolor/` | `icons/hicolor/` | Nada. Van el logo (`pulso-linux`) y el del menú (`start-here-pulso`) |

El isotipo lo usa el tema de prueba de Plymouth de la fase 0
(`pruebas/fase0/instalacion/plymouth/generar.py`), que lo pone a 560 px
de ancho en una pantalla de 1080 líneas. Con 1120 px alcanza para una
pantalla 4K sin agrandarlo.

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
tema del escritorio sale de `srcpkgs/pulso-artwork/files/tema.py`; GRUB,
Plymouth y SDDM anotarán acá lo que usen.
