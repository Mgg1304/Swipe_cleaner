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
- En Android 14 o superior, si concedes acceso solo a algunas fotos, solo verás esas. Concede acceso a todas para limpiar la galería completa.
- En iPhone, las fotos eliminadas van a "Eliminados recientemente" durante 30 días.
## Tecnología
 
Hecha con Flutter. Usa los paquetes `photo_manager` y `photo_manager_image_provider` para acceder a la galería y `shared_preferences` para recordar las fotos conservadas. El código está en `lib/main.dart`.
 
## Obtener el APK de Android sin instalar Flutter
 
1. Crea un repositorio nuevo en GitHub (puede ser privado).
2. Sube el contenido de esta carpeta (incluida `.github/`).
3. Ve a la pestaña **Actions** y espera a que termine "Build APK" (unos 5-8 min).
4. Descarga `app-release.apk` desde **Releases** (o desde los artefactos del workflow).
5. Cópialo al móvil, ábrelo y permite instalar desde orígenes desconocidos.
Cada vez que hagas push a `main` se genera un APK nuevo. El APK está firmado con la clave de depuración, así que sirve para uso personal pero no para publicarlo en Play Store.
 
