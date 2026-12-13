# Datos variables

Abrí **Archivo → Datos variables…** (⇧⌘B) en un diseño con al menos un texto visible y desbloqueado. Cada fila se aplica a una copia en memoria y genera una página de PDF. Las capas bloqueadas se conservan, las ocultas se omiten y el original queda intacto. La hoja trabaja localmente y no inicia impresiones ni envíos.

Para probarlo con la plantilla **Inventario**, abrí [Inventario.csv](../designs/Inventario.csv) y vinculá `07` con `Numero`, `ESTUDIO` con `Seccion`, `CABLES` con `Articulo` y `USB-C  /  1 m` con `Detalle`. Para una serie sin archivo, elegí **Numeración**, activá solo el texto `07` y usá dos dígitos mínimos para que el contador entre junto a la línea.

## Preparar un lote

1. En **Archivo CSV**, elegí un archivo de texto UTF-8. La primera fila contiene los nombres de las columnas. Si la detección automática se equivoca, cambiá **Separador**. Podés hacerlo sin volver a abrir el archivo.
2. En **Textos del diseño**, elegí una columna para cada texto que quieras sustituir. Podés repetir una columna en varios textos. **Conservar** mantiene el original. Si hay un único texto y una única columna, la hoja los vincula automáticamente. **Restablecer** quita las asignaciones del origen activo.
3. Revisá el resultado con las flechas o escribí el número de fila. También podés usar **⌥⌘←** y **⌥⌘→**. Pasá el puntero sobre un texto de la lista para ubicarlo en la etiqueta y usá la lupa para ampliar.
4. Ajustá **Densidad** y verificá las medidas en milímetros. Cuando termine la revisión, usá **Ver aviso** para ir a la próxima fila observada. **Exportar PDF…** abre el panel de guardado. Si quedan avisos, primero te pide confirmación.

### Ejemplo de CSV

```csv
Producto;Código;Precio
"Té negro, hebras";0007;"1.250,00"
"Caja ""Sur""; grande";0008;"2.100,50"
```

Con punto y coma como separador, la segunda etiqueta recibe el nombre `Caja "Sur"; grande` y el código `0008`. Los valores se leen como texto literal, incluidos espacios y ceros. La aplicación no interpreta fórmulas.

- Se admiten coma, punto y coma y tabulación. La detección automática cuenta separadores fuera de comillas en el encabezado. Si hay un empate, elegí el separador manualmente.
- Se admite la marca BOM inicial de UTF-8 y los finales de línea LF, CRLF y CR. Encerrá entre comillas dobles los campos que contengan el separador o saltos de línea. Para escribir una comilla literal dentro de ese campo, duplicala.
- Los nombres de columna deben ser únicos, sin distinguir mayúsculas y minúsculas. Se quitan los espacios de los extremos del encabezado. Cada registro debe tener la misma cantidad de campos.
- Se omiten las líneas completamente vacías fuera de las comillas. Los campos vacíos sí se conservan. En un archivo de una sola columna, escribí `""` para representar un valor vacío.
- El lector conserva los saltos y las tabulaciones dentro de los valores. Al sustituirlos, cada salto o tabulación pasa a ser un espacio porque los textos del editor son de una sola línea.
- Los errores de sintaxis indican la línea física del archivo y, cuando corresponde, la columna. La navegación por **Fila** empieza en 1 después del encabezado y coincide con las páginas del PDF.

### Numeración

En **Numeración**, indicá **Inicio**, **Cantidad**, **Prefijo** y **Dígitos mínimos**. Marcá **Usar número** en uno o varios textos. Con inicio `98`, cantidad `3`, prefijo `L-` y tres dígitos obtenés `L-098`, `L-099` y `L-100`. La serie avanza de uno en uno y nunca recorta cifras. Si solo hay un texto, aparece marcado al abrir este modo.

Los dos orígenes mantienen sus asignaciones por separado mientras la hoja está abierta. Elegir otro archivo inicia una nueva asignación. Al cerrar la hoja se descartan los datos y la configuración del lote.

## Revisión y tamaño físico

La revisión procesa todas las filas y señala contenido recortado, textos superpuestos, cruces con líneas, textos sobre imágenes, valores asignados vacíos y etiquetas en blanco. Se usan las cajas de los elementos, incluida el área transparente de las imágenes. Revisá visualmente los avisos si el diseño usa una imagen de fondo. La revisión no cambia el tamaño de la letra ni elimina filas.

El PDF contiene el mapa de bits monocromático de `LabelRenderer`, con el umbral y el desplazamiento del rollo aplicados una vez. No se agregan márgenes, marcas de referencia ni resaltados. La relación de aspecto se conserva. Dividí los píxeles de cada lado por la densidad para obtener milímetros. Un lienzo de 228 × 96 píxeles a **8 puntos/mm** produce páginas de **28,5 × 12 mm**. El PDF usa 72 puntos por pulgada y el texto queda rasterizado.

La exportación escribe un archivo temporal en el volumen de destino, lo cierra y comprueba la cantidad de páginas antes de moverlo o reemplazar el archivo elegido. **Detener** cancela el trabajo entre filas y descarta el temporal. El PDF final conserva el orden de los registros, incluso si confirmaste una etiqueta en blanco.

## Límites

| Recurso | Límite |
| --- | --- |
| Archivo CSV | 4 MiB, UTF-8 sin caracteres nulos |
| Columnas | 64 |
| Campo o encabezado | 4096 bytes UTF-8 |
| Filas de datos o números | 1 a 5000 |
| Lote por pasada | 268 435 456 píxeles en total. Con un lienzo de 2048 × 2048 entran 64 filas |
| Serie | Inicio desde 0, último valor hasta `Int.max`, de 1 a 19 dígitos mínimos y prefijo de hasta 128 bytes UTF-8 |
| Densidad | 1 a 64 puntos/mm. Admite decimales con coma o punto |

## Integración

Requiere macOS 14 o posterior y Swift 6. La hoja usa SwiftUI, AppKit y el alias `@ViewState` del proyecto. No requiere paquetes externos. En una presentación con `.sheet(item:)`, devolvé directamente la vista del caso correspondiente.

```swift
VariableDataSheet(document: document, roll: roll)
```

Para presentar la hoja desde un booleano, aplicá el modificador a la vista que contiene el botón.

```swift
@ViewState private var showData = false

// Dentro del body
Button("Datos variables…") { showData = true }
    .variableDataSheet(isPresented: $showData, document: document, roll: roll)
```

El núcleo se puede usar sin la interfaz. El siguiente ejemplo presupone que `textID` identifica un texto y que el CSV tiene una columna `Código`. Los índices de la API empiezan en cero. Ejecutá la lectura, la revisión y la exportación fuera del actor principal. El código que llama a la API decide cómo presentar los avisos y cuándo autorizar la exportación.

```swift
let table = try VariableCSV(contentsOf: inputURL).table(delimiter: .semicolon)
let batch = try VariableBatch(document: document, roll: roll, data: table,
                              assignments: [textID: "Código"])
let first = try batch.preview(at: 0)
let issues = try batch.review()
if issues.isEmpty {
    try batch.exportPDF(to: outputURL, dotsPerMillimeter: 8)
}
```

Para una serie, creá la tabla con `try VariableDataTable(start: 98, count: 3, prefix: "L-", minimumDigits: 3)` y asigná `VariableDataTable.numberColumn`. Tanto `review` como `exportPDF` admiten un cierre de progreso que recibe el número de filas completadas y comprueban la cancelación de la tarea.

Las pruebas usan datos sintéticos y archivos temporales. Se pueden ejecutar sin abrir la aplicación ni conectar dispositivos.

```sh
swift test --scratch-path .build/variable-batch --filter VariableData
```
