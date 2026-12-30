# Pulso Linux: reglas para quien trabaje en este repositorio

- **Base:** Void Linux glibc (runit, xbps, dracut). Las plantillas van en
  `srcpkgs/` con el formato de `xbps-src`; la CI las copia sobre un
  `void-packages` limpio. Un paquete que reemplaza a uno de Void lleva
  el **mismo nombre**, `revision=100` o más y el repositorio de Pulso
  primero en `/etc/xbps.d/` (`00-pulso.conf`).
- **Cambio en la instalación** (`pulso-install`, Calamares, la ISO): si
  los equipos ya instalados también lo necesitan, va con su arreglo en
  `pulso-fixes`, en el mismo PR (regla heredada de Lázaro Linux; en un
  sistema *rolling* es todavía más importante).
- **Versiones fijadas** en `config.env`. Al cambiar una, la CI de la
  fase 0 tiene que seguir en verde.
- **Nombres:** los comandos que ve la persona se llaman `pulso-*` en
  inglés; todo el texto que ve (ventanas, manual) va en español, inglés y
  portugués con `.po`. Los scripts internos y los documentos del
  repositorio van en español.
- **Plan y decisiones:** `docs/plan-pulso-linux.md` (plan corregido),
  `docs/notas-fase-0.md` y `docs/notas-fase-1.md` (condiciones y pruebas
  de cada fase) y
  `docs/arquitectura-x86-64-v3-v4.md` (optimización futura, no entra en
  la versión 1).
