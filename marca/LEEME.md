# Marca de Pulso Linux

Archivos del kit de marca (pulso-linux-brand-kit-v2, versión 2.0.0, del
19-12-2026) que el repositorio usa. Julián confirmó el 20-12-2026 que los
archivos del kit se pueden publicar en este repositorio.

| Archivo | Origen | Qué se le hizo |
|---|---|---|
| `isotipo.png` | `logos/native_2k/pulso-symbol-standalone-2048x2048.png` (sha256 `8af875ab…234b63`) | Recortado a lo que se ve (alfa > 20: 1774x970) y reducido a 1120 px de ancho (Lanczos). Sin redibujar ni recolorear. |

Lo usa el tema de prueba de Plymouth de la fase 0
(`pruebas/fase0/instalacion/plymouth/generar.py`), que lo pone a 560 px
de ancho en una pantalla de 1080 líneas. Con 1120 px alcanza para una
pantalla 4K sin agrandarlo.

Los colores, tipografías y el resto del kit están resumidos en
`docs/plan-pulso-linux.md`; los temas de la fase 1 (GRUB, Plymouth,
LightDM, SDDM, fondos) traerán acá lo que usen.
