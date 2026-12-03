# Swipe Cleaner
 
Aplicación móvil para limpiar la galería de fotos del teléfono de forma rápida, con la mecánica de deslizar de Tinder: cada foto aparece como una tarjeta y decides en un gesto si te la quedas o la eliminas.
 
## Qué hace
 
- Muestra las fotos de tu galería una a una, como tarjetas.
- **Desliza a la izquierda** para marcar la foto para eliminar.
- **Desliza a la derecha** para conservarla.
- También puedes usar los botones de la parte inferior: ✕ (eliminar), ↩ (deshacer) y ❤ (conservar).
- Mientras arrastras, aparece un sello sobre la foto (**ELIMINAR** o **CONSERVAR**) que se hace más visible cuanto más deslizas.
- Se ve la siguiente foto detrás de la actual, para que el ritmo sea fluido.
## Cómo se eliminan las fotos
 
Las fotos marcadas para eliminar **no se borran al instante**. Se acumulan en una lista pendiente y, cuando quieras, pulsas el botón **"Eliminar N fotos del móvil"** para borrarlas todas de una vez. El sistema te pide confirmación una sola vez en lugar de una por foto. Si cancelas ese diálogo, no se borra nada.
 
Si te equivocas, el botón de deshacer recupera la última decisión, tanto si era conservar como eliminar.
 
## Memoria de lo que conservas
 
Las fotos que marcas como "conservar" se recuerdan en el dispositivo, así que no vuelven a aparecer la próxima vez que abras la app. Solo verás las fotos que aún no has revisado.
 
## Permisos y privacidad
 
- Solo necesita permiso de acceso a las **fotos** (imágenes). No toca vídeos ni audio.
- La app no se conecta a internet ni envía tus fotos a ningún sitio: todo ocurre en tu móvil.

<<<<<<< HEAD
Aplicación móvil para limpiar la galería de fotos del teléfono de forma rápida, con la mecánica de deslizar de Tinder: cada foto aparece como una tarjeta y decides en un gesto si te la quedas o la eliminas.

## Qué hace

- **Desliza a la izquierda** para marcar la foto para eliminar.
- **Desliza a la derecha** para conservarla.
- También puedes usar los botones de la parte inferior: ✕ (eliminar), ↩ (deshacer) y ❤ (conservar).
- Mientras arrastras, aparece un sello sobre la foto (**ELIMINAR** o **CONSERVAR**) que se hace más visible cuanto más deslizas.

## Dos formas de revisar

Desde la pantalla de inicio puedes elegir:

1. **Revisar todas las fotos**: recorres tu galería completa, de la más reciente a la más antigua.
2. **Revisar mes a mes**: eliges un mes de la lista (con miniatura y fotos pendientes) y revisas solo las de ese mes, una a una. No hay ningún botón para borrar un mes entero.

## Cambiar de opinión

Con el interruptor **"Incluir fotos ya revisadas"** puedes volver a revisar fotos que ya habías decidido, tanto en el modo "todas" como en cualquier mes:

- Las fotos que conservaste vuelven a aparecer, con una etiqueta **"Conservada"**.
- Si deslizas a la izquierda una foto conservada, pasa a estar marcada para eliminar.
- Si deslizas a la derecha una foto marcada para eliminar (que aún no has borrado), pasa a conservada.

Los meses completamente revisados se marcan con un ✓ y siempre puedes volver a abrirlos.

## Cómo se eliminan las fotos

Las fotos marcadas para eliminar **no se borran al instante**. Se acumulan en una lista pendiente (que se mantiene aunque cambies de mes o de modo) y, cuando quieras, pulsas el botón **"Eliminar N fotos del móvil"** para borrarlas todas de una vez. El sistema te pide confirmación una sola vez en lugar de una por foto. Si cancelas ese diálogo, no se borra nada.

El botón de deshacer recupera la última decisión dentro de la revisión en curso, volviendo la foto a su estado anterior.

## Memoria de lo que conservas

Las fotos que marcas como "conservar" se recuerdan en el dispositivo, así que no vuelven a aparecer como pendientes la próxima vez que abras la app (salvo que actives "Incluir fotos ya revisadas").

## Permisos y privacidad

- Solo necesita permiso de acceso a las **fotos** (imágenes). No toca vídeos ni audio.
- La app no se conecta a internet ni envía tus fotos a ningún sitio: todo ocurre en tu móvil.
- En Android 14 o superior, si concedes acceso solo a algunas fotos, solo verás esas. Concede acceso a todas para limpiar la galería completa.
- En iPhone, las fotos eliminadas van a "Eliminados recientemente" durante 30 días.

## Tecnología

Hecha con Flutter. Usa los paquetes `photo_manager` y `photo_manager_image_provider` para acceder a la galería y `shared_preferences` para recordar las fotos conservadas. El código está en `lib/main.dart`.

## Obtener el APK de Android sin instalar Flutter
=======

>>>>>>> 2b0991c424541355f9a662faa99c51e7e41c5e37


<<<<<<< HEAD
Cada vez que hagas push a `main` se genera un APK nuevo. El APK está firmado con la clave de depuración, así que sirve para uso personal pero no para publicarlo en Play Store.
=======
>>>>>>> 2b0991c424541355f9a662faa99c51e7e41c5e37
