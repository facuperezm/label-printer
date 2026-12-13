<p align="center"><img src="assets/brand/AppIcon.png" width="112" height="112" alt="Ícono de Label Studio"></p>

<h1 align="center">Label Studio para Mac</h1>

<p align="center">Diseñá, guardá e imprimí etiquetas en blanco y negro. Funciona localmente, sin cuenta ni suscripción.</p>

<p align="center"><strong><a href="../../releases/latest">Descargar la última versión para macOS</a></strong> · <a href="docs/RELEASE.md#verificar-una-descarga">Verificar el ZIP</a> · <a href="docs/COMPATIBILITY.md">Ver impresoras</a> · <a href="docs/README.en.md">English guide</a></p>

<p align="center"><img src="docs/previews/editor.png" width="900" alt="Editor de Órbita con la biblioteca plegada, texto seleccionado e inspector de capas"></p>

**macOS 14 o posterior · Apple Silicon e Intel · [Licencia MIT](LICENSE)**

> El ZIP de esta versión tiene firma local *ad hoc*, sin Developer ID ni [notarización de Apple](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution). macOS puede bloquear la apertura de una descarga. Podés [compilar desde el código](#compilar-en-tu-mac) con las herramientas de Apple.

## Tu primera etiqueta

1. En la [última versión](../../releases/latest), descargá el ZIP de **Label Studio** para macOS. Descomprimilo, copiá **Label Studio** a Aplicaciones y abrila. Para probar el editor podés dejar la impresora apagada.
2. Elegí **Órbita**, **Inventario** o una de las otras cuatro plantillas. La primera edición guarda una copia en **Mis diseños**.
3. Seleccioná un objeto en el lienzo o en **Capas**. Arrastrá para moverlo, usá las esquinas para cambiar su tamaño o escribí las coordenadas en el inspector.
4. Elegí **Impresoras y papel** para configurar la salida. La imagen central muestra el mapa de bits final. La cuadrícula y las guías quedan fuera de la impresión.
5. Para hacer una prueba sin gastar papel, elegí **Exportar → PDF a tamaño real…** y luego **Exportar PDF…**. Para imprimir, empezá con una copia y comprobá las medidas en papel.

## ¿Qué impresoras funcionan?

| Tengo… | Cómo empezar | Qué se comprobó |
| --- | --- | --- |
| Una impresora que aparece en macOS | Elegí **Impresoras del Mac → Imprimir…**. En el panel seleccioná el equipo y el papel. Usá una página por hoja al 100 %. | Panel nativo, validación de márgenes, escala y PDF. La compatibilidad por USB, Wi-Fi, Ethernet, AirPrint o Bluetooth depende de la cola y el controlador disponibles en la Mac. |
| Una P11 compatible con L11 | **Conectar Bluetooth → Cercanas → Probar conexión → Usar impresora**. La prueba verifica el servicio sin imprimir. | Una P11 real respondió `AA` por BLE a trabajos de 2.769 bytes. El perfil estándar es de 228 × 96 px con papel precortado. [Detalles y calibración](docs/P11.md). |
| Un modelo con ZPL II, TSPL/TSPL2 o ESC/POS documentado | **Exportar → ZPL, TSPL o ESC/POS…**. Para canales RAW compatibles, el menú de destino también ofrece **Impresión térmica directa…**. | [Archivos](docs/FORMATS.md) verificados píxel por píxel. [Envío directo experimental](docs/DIRECT.md) de una copia por TCP local o BLE transparente, probado por simulación. |
| Un modelo que solo usa una app propietaria | Consultá la [matriz por modelo](docs/COMPATIBILITY.md#matriz-por-modelo). También podés exportar PNG o PDF para otra aplicación. | El tipo de conector por sí solo no determina qué protocolo acepta el equipo. |

Si el equipo aún no figura en el sistema, consultá [cómo añadir impresoras en macOS](https://support.apple.com/es-es/guide/mac-help/mh14004/mac). Para modelos con distintos modos de impresión, verificá el lenguaje y el firmware antes de usar una salida directa.

**Ante un envío incierto, revisá el papel antes de repetirlo.** Label Studio distingue la entrega a macOS, el envío de bytes y la confirmación de la P11. Ningún trabajo interrumpido se reanuda automáticamente. La P11 exige confirmación individual antes de pasar a la siguiente copia.

## Herramientas de diseño

<p align="center"><img src="docs/previews/orbita.png" alt="Órbita, sérum nocturno con un planeta y fases lunares" width="228"> <img src="docs/previews/despensa.png" alt="Cosecha, café de finca" width="228"> <img src="docs/previews/inventario.png" alt="Inventario 07, cables USB-C" width="228"></p>

- **Capas**. Editá texto, líneas e imágenes. Reordená, duplicá, bloqueá u ocultá elementos. Usá guías magnéticas para alinear y mantené ⌥ al arrastrar para ignorarlas.
- **Medidas**. Elegí un formato de papel o un lienzo de 32 a 2.048 px por eje para macOS. El tamaño de impresión se expresa en milímetros. El perfil L11 mantiene aparte sus formatos de 228 × 96 y 176 × 96 px.
- **QR y Code 128**. Insertá códigos como imágenes con margen blanco. Conservá el tamaño original y probá la lectura en papel antes de una tanda.
- **[CSV, TSV y numeración](docs/DATA.md)**. Vinculá columnas con textos, revisá avisos de recorte y superposición y generá un PDF con una etiqueta por página. Para probarlo, abrí **Inventario** y usá el [CSV de ejemplo](designs/Inventario.csv).
- **Diseños portátiles**. Guardá una copia editable `.labelstudio`. Abrirla crea una copia local sin reemplazar otros diseños ni importar impresoras. [Ejemplo de Órbita](designs/Orbita.labelstudio).

| Acción | Teclas |
| --- | --- |
| Nuevo, abrir o duplicar diseño | ⌘N · ⌘O · ⌘D |
| Guardar o exportar una copia editable | ⌘S · ⇧⌘S |
| Deshacer o rehacer | ⌘Z · ⇧⌘Z |
| Insertar texto o imagen | ⇧⌘T · ⇧⌘I |
| Duplicar capa | ⇧⌘D |
| Ajustar el lienzo o mostrar el inspector | ⌘0 · ⌥⌘I |
| Datos variables o exportar PNG | ⇧⌘B · ⇧⌘E |
| Imprimir en el destino elegido o usar el panel de macOS | ⌘P · ⇧⌘P |
| Historial L11 o configuración | ⌘Y · ⌘, |

## Privacidad y archivos

La app funciona sin servicios en la nube ni telemetría. Guarda los diseños, las imágenes, las impresoras elegidas, la calibración y el historial L11 en `~/Library/Application Support/Label Studio/`. Para hacer una copia de seguridad, cerrá la app y conservá `library.json` y `history.json` en privado. En **Historial** podés borrar los registros y desactivar las miniaturas de envíos futuros.

Un diseño editable incluye sus textos e imágenes, **también las capas ocultas**. Para compartir únicamente el resultado visible, exportá PNG o PDF. El envío directo TCP transmite datos sin cifrar, así que usalo solo en una red de confianza. [Privacidad y contribuciones](CONTRIBUTING.md).

## Compilar en tu Mac

Con Swift 6 y Xcode o las Command Line Tools de Apple, ejecutá desde la raíz del proyecto

```sh
./scripts/build-app.sh
open "dist/Label Studio.app"
```

Para Bluetooth, abrí el paquete de la app, que contiene la descripción del permiso. macOS puede volver a pedirlo después de recompilar. Para verificar el código y preparar un ZIP universal podés ejecutar

```sh
swift test -c release
./scripts/package-release.sh
```

Las pruebas usan imágenes sintéticas, relojes simulados y transportes en memoria. No buscan impresoras ni consumen papel. El proyecto usa SwiftUI, AppKit, Core Graphics, Core Text, Core Image, Core Bluetooth y Network, sin paquetes externos.

[Guía de distribución](docs/RELEASE.md) · [Cómo contribuir](CONTRIBUTING.md) · [Investigación y próximos pasos](docs/ROADMAP.md)
