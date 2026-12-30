# Repositorio de paquetes de Pulso

Los equipos con Pulso bajan sus paquetes de una Release de GitHub que se
llama [`repo`](https://github.com/Entropio1984/pulso-linux/releases/tag/repo).
Esta carpeta tiene los programas que la llenan. Las razones de cada
decisión están en las [notas de la fase 1](../docs/notas-fase-1.md),
sección 2.

En cada cambio, la CI compila los paquetes nuevos, los prueba y ensaya la
publicación en otra Release (`repo-pruebas`) con una clave de un solo uso.
Para los equipos solo publica el flujo **Publicar paquetes**, y espera
siempre la aprobación de Julián.

---

## Crear la clave (una sola vez)

Con esta clave se firma cada paquete. Los equipos solo aceptan lo que
lleve su firma, así que hay dos reglas:

- **La clave privada no pasa por ningún chat ni por el repositorio.** Solo
  va a los secretos de GitHub y a una copia fuera de internet.
- **No se puede perder.** Sin ella, los equipos ya instalados no reciben
  nada más, y habría que ponerles otra clave a mano, uno por uno.

### 1. En tu computador

Hace falta `openssl` (viene en casi todos los Linux).

```sh
curl -LO https://raw.githubusercontent.com/Entropio1984/pulso-linux/main/repo/crear-clave.sh
sh crear-clave.sh
```

Pide una frase dos veces y deja dos archivos en `~/clave-pulso`:

| Archivo | Qué es |
|---|---|
| `pulso.pem` | La clave **privada**, cifrada con tu frase |
| `pulso.pub.pem` | La clave pública |

Copia la carpeta en una memoria USB que quede guardada, y anota la frase
en otro lugar (papel o un gestor de contraseñas). Una sin la otra no
sirve.

### 2. En GitHub

En el repositorio, **Settings**, **Environments**, **New environment**.
Ponle `publicar` y toca **Configure environment**. Ahí:

1. Marca **Required reviewers** y agrégate. No marques **Prevent
   self-review**: no podrías aprobar lo que tú mismo empieces.
2. Desmarca **Allow administrators to bypass configured protection
   rules**.
3. Toca **Save protection rules**.
4. En **Deployment branches and tags** elige **Selected branches and
   tags** y agrega dos reglas con **Add deployment branch or tag rule**:
   una de tipo **Branch** con `main` y otra de tipo **Tag** con `v*`.
5. En **Environment secrets**, con **Add environment secret**, agrega los
   dos:

| Nombre | Valor |
|---|---|
| `PULSO_CLAVE` | Todo lo que muestra `cat ~/clave-pulso/pulso.pem`, con las líneas `BEGIN` y `END` |
| `PULSO_CLAVE_FRASE` | La frase |

Al terminar puedes borrar `~/clave-pulso` de tu computador: queda la copia
de la USB.

### 3. La clave pública

`pulso.pub.pem` sí se comparte: entra al repositorio como
`repo/pulso.pub.pem` en un PR. Antes de firmar, el flujo revisa que sea la
pareja de la privada.

Está desde el 30 de diciembre de 2026, con la huella
`33:84:f1:c3:5c:49:1d:92:64:03:90:46:4f:27:27:57`. Los equipos la traen
puesta: `pulso-base` la lleva en el formato de xbps
(`srcpkgs/pulso-base/files/claves/`), y la CI revisa que sean la misma.

> No actives **Enable release immutability** en los ajustes del
> repositorio: con eso GitHub no deja cambiar el índice, y no se podría
> publicar nada más.

---

## Publicar

1. En **Actions**, **Publicar paquetes**, **Run workflow**, elige desde
   dónde:
   - una **etiqueta `vX.Y`**, sin nombrar paquetes: publica todo lo nuevo
     de esa versión;
   - **`main`**, con los nombres de los paquetes: es para lo que Void
     obliga a recompilar, como `nvidia470` cuando cambia el kernel.
2. El primer paso muestra qué les va a llegar a los equipos. La corrida se
   queda esperando: toca **Review deployments**, marca `publicar` y
   después **Approve and deploy**.
3. Firma, sube y, al final, instala todo desde la dirección real en un
   Void limpio. Si eso falla, vuelve solo el índice anterior.

Puede quedarse varios minutos esperando sin que pase nada malo: GitHub
muestra cada cambio con atraso, y el flujo no sigue hasta verlo. Mientras
tanto los equipos usan el índice anterior.

No publica si la CI no terminó bien en ese mismo commit.

## Volver atrás

Si un paquete publicado da problemas: el mismo flujo, con la acción
**volver**. A los pocos minutos los equipos dejan de ver la última
publicación. Los que ya la instalaron se quedan con ella, porque xbps no
baja de versión solo: para esos hay que publicar la corrección con una
`revision` más alta.

## Si cambia una plantilla

Sube su `revision` (o su `version`). La CI falla si una plantilla ya
publicada cambia y su versión no: a los equipos que la tienen, el cambio
no les llegaría nunca.

---

## Qué hace cada programa

| Programa | Qué hace | Quién lo corre |
|---|---|---|
| `crear-clave.sh` | Crea la clave. Nunca pisa una que ya existe | Julián, una vez |
| `plan.py` | Dice qué se compila y qué falta publicar, y junta lo nuevo con lo publicado | la CI y el flujo |
| `firmar.sh` | Firma en un contenedor sin red, con la clave solo en memoria | el flujo, ya aprobado |
| `indice.sh` | Agrega los paquetes al índice de xbps y los firma. Lo llama `firmar.sh` | |
| `firmas.sh` | Revisa con `openssl` que la clave sea la pareja de la pública y que cada firma sea buena | |
| `publicar.py` | Lee lo publicado, sube a la Release y cambia el índice sin borrarlo antes. También vuelve atrás | la CI y el flujo |
| `clave-plist.py` | Pasa la clave pública al formato de xbps, para que los equipos la traigan puesta | las pruebas; con lo que escribe se hizo la de `pulso-base` |

Las pruebas están en [`pruebas/fase1`](../pruebas/fase1): `f1-1-firma.sh`,
`f1-2-simulada.py` (corta la publicación en cada paso) y
`f1-2-release.sh` (una Release de verdad).
