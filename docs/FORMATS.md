# Exportar archivos térmicos

Elegí el lenguaje que admite el equipo y revisá el giro en la vista previa. **Guardar…** abre el panel de macOS y crea un archivo local para una etiqueta. Esta acción no se conecta a una impresora. El archivo sí contiene órdenes de impresión que un equipo compatible puede interpretar.

| Formato | Archivo | Qué tenés que comprobar |
| --- | --- | --- |
| ZPL II | `.zpl`, texto ASCII | Compatibilidad con `^GF`, origen y tamaño del rollo ya configurados. |
| TSPL o TSPL2 | `.tspl`, binario | Soporte de `BITMAP` y resolución del cabezal. Revisá la separación y el sentido de avance configurados. |
| ESC/POS gráfico | `.escpos`, binario | Soporte de `GS ( L` con las funciones 112 y 50. Es la opción inicial de ESC/POS. |
| ESC/POS clásico | `.escpos`, binario | Soporte explícito de `GS v 0`. Epson lo considera obsoleto. |

Conservá los bytes de los archivos binarios. Un editor de texto puede alterar los ceros o los saltos de línea de la imagen. La extensión por sí sola no garantiza compatibilidad.

## Tamaño y giro

Cada píxel del lienzo monocromático equivale a un punto. La exportación conserva el umbral y los desplazamientos que ya aplicó el editor. Podés mantener la orientación original, girar 90° a la derecha o a la izquierda, o girar 180°. El giro se aplica a los píxeles antes de codificarlos. Los ajustes existentes del equipo, como el espejo o el origen, siguen vigentes.

Las filas se leen desde arriba, con el punto izquierdo en el bit más significativo. Se reservan `(ancho + 7) / 8` bytes por fila con división entera. Los bits sobrantes a la derecha siempre representan blanco.

Por ejemplo, un lienzo de **228 × 96** usa 29 bytes por fila, con cuatro puntos blancos de relleno y 2784 bytes de imagen. Un giro de 90° da **96 × 228**, con 12 bytes por fila y 2736 bytes de imagen. El ancho en bytes puede ocupar más puntos que el diseño. Comprobá el área imprimible y los límites de memoria, ancho y alto del modelo. La app no recorta ni reescala para que entre.

## Cómo se codifica

### ZPL II

Un único formato [`^XA` a `^XZ`](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-xa.html) contiene campos [`^FO`](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-fo.html) y [`^GFA`](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-gf.html) terminados en `^FS`. Un bit en 1 marca negro. Cada byte se escribe con dos dígitos hexadecimales. Ambos contadores de longitud indican bytes de la imagen sin codificar. Las imágenes grandes se dividen en campos de hasta 99.999 bytes, siempre por filas completas, con el origen vertical de cada franja en puntos.

El archivo usa la resolución y el papel configurados. Se omiten [`^PW`](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-pw.html) y [`^LL`](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-ll.html) para evitar cambios que puedan afectar a otros trabajos. Si usás material continuo, configurá también el largo de etiqueta antes de interpretar el archivo.

### TSPL y TSPL2

El manual de TSC define [`SIZE`](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=19) en milímetros con 8, 12 o 24 puntos/mm para cabezales nominales de 203, 300 o 600 ppp. La elección cambia las medidas declaradas y conserva los píxeles. Para 228 × 96 puntos a 203 ppp, el encabezado empieza con `SIZE 28.5 mm,12 mm`. Se usa el ancho útil y se redondea hacia arriba a la milésima de milímetro para evitar que el truncamiento descarte el último punto.

Después de `SIZE`, [`CLS`](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=44) limpia el búfer de imagen. [`BITMAP` y su ejemplo binario](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=85) indican origen 0,0, ancho en bytes, alto en puntos y modo 0 de sobrescritura. Los datos crudos empiezan inmediatamente después de la última coma. **0 representa negro y 1 representa blanco**, incluso en el relleno. Cada orden termina con CR y LF. [`PRINT 1,1`](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=12) indica un juego de una copia. No se modifica la separación ni se usa [`DIRECTION`](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=35), que TSC guarda en memoria.

### ESC/POS

Ambas variantes requieren modo estándar, inicio de línea y búfer vacío. Usan escala normal, la densidad configurada en el equipo, un bit en 1 para imprimir y números de 16 bits con el byte bajo primero.

- El formato gráfico usa [`GS ( L`, función 112](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl_fn112.html) para cargar datos monocromáticos en el búfer. Ambos ejes se indican en puntos. La longitud incluye diez bytes de parámetros y hasta 65.525 bytes de imagen. Cada franja de filas completas se cierra con [la función 50](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl_fn50.html).
- El formato clásico usa [`GS v 0`](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lv_0.html) en modo 0. Un encabezado de ocho bytes indica el ancho en **bytes** y el alto en **puntos**, seguido de toda la imagen.

La ejecución de las órdenes de raster puede avanzar papel por la altura de la imagen. El exportador no agrega avance extra, corte, apertura de cajón, reinicio, calibración ni guardado de configuración.

Epson advierte que algunos modelos pueden interpretar [órdenes en tiempo real](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/realtime_commands.html) incluso dentro de los datos gráficos. Desactivarlas mediante [`GS ( D`](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cd.html) cambia la configuración hasta un reinicio. Para evitarlo, las dos variantes revisan el archivo completo y devuelven `ThermalFormatError.realTimeCommandInRaster` si detectan una secuencia compatible con `DLE EOT`, `DLE ENQ` o `DLE DC4`. El control es conservador y puede descartar imágenes que un modelo concreto aceptaría. Si aparece este aviso, probá otro giro o un formato que también admita tu equipo.

## API de LabelCore

Partí de un `MonochromeBitmap` ya renderizado. El nombre sugerido por la hoja se usa solo en el panel de guardado y queda fuera de las órdenes.

```swift
let raster = ThermalRaster(bitmap: bitmap, orientation: .original)
let preview = try raster.image()
let zpl = try raster.data(for: .zpl)
let tspl = try raster.data(for: .tspl(resolution: .dpi203))
let graphics = try raster.data(for: .escPOSGraphics)
let classic = try raster.data(for: .escPOS)
```

`width` y `height` indican puntos útiles. `bytesPerRow` incluye el relleno. `ThermalOrientation` admite `.original` (predeterminada), `.clockwise`, `.upsideDown` y `.counterclockwise`. `TSPLResolution` admite `.dpi203`, `.dpi300` y `.dpi600`. Cada `ThermalFormat` ofrece `fileExtension`. En SwiftUI, presentá `ThermalExportSheet(bitmap: bitmap, name: name)`.

## Verificación sin conexión

```sh
swift test --scratch-path .build/formats --filter ThermalFormatTests
```

Las pruebas decodifican cada archivo y comparan los píxeles con una rotación independiente. Cubren los lienzos originales, tamaños personalizados hasta 2048 × 2048, relleno, polaridad, unidades, bytes de control dentro de la imagen y límites entre franjas. También comparan la imagen de vista previa con los píxeles esperados. Estas pruebas no verifican el firmware, los márgenes físicos ni el avance real del papel.
