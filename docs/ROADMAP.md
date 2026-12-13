# Hoja de ruta de Label Studio

**Propuesta de prioridades · 13 de diciembre de 2026 · macOS 14 o posterior**

La primera meta es que alguien pueda abrir un diseño, elegir su papel y obtener **una etiqueta a la escala esperada**. Después, repetir el proceso con datos variables sin desperdiciar un rollo ni duplicar números de serie. El editor y la exportación tienen que funcionar localmente, sin cuenta y sin buscar dispositivos al abrir la app.

El orden de las próximas mejoras se basa en cuántos flujos habilita cada una, qué errores evita, cómo se puede probar y cuánto depende de equipos o licencias externas. Las referencias describen funciones observables en editores profesionales. No constituyen una medición de demanda ni un compromiso de fechas. Consultá la [matriz de compatibilidad](COMPATIBILITY.md) para saber qué se probó con hardware.

## Funciones incluidas en la versión 1.1.0

Estos criterios ayudan a repetir la verificación de cada función con diseños de prueba.

| Área | Alcance | Cómo verificarla |
| --- | --- | --- |
| Impresión de macOS y PDF | Configurar el tamaño físico, la posición y los márgenes. Imprimir desde el panel del sistema o guardar un PDF de una etiqueta. | Comparar la página del PDF con las medidas elegidas y sus píxeles con la vista previa. Cambiar papel u orientación y comprobar el área útil. Cancelar debe dejar la cola intacta. |
| Lienzo y diseños portátiles | Medidas personalizadas de 32 a 2.048 px por eje para macOS. Abrir y guardar una copia editable [`.labelstudio`](../Sources/LabelCore/Storage/LabelFile.swift). | Probar ambos extremos del rango, un ancho impar y un diseño anterior. Rechazar tamaños inválidos y versiones desconocidas. La copia conserva lienzo, objetos e imágenes, sin destinos, historial ni configuración Bluetooth. |
| Guías y capas | Alinear, ordenar, duplicar, bloquear y ocultar objetos. | Cambiar el zoom y las guías sin modificar el mapa impreso. Reordenar dos objetos superpuestos, deshacer y obtener los mismos píxeles. Verificar que una capa oculta quede fuera del trabajo y que una bloqueada conserve su posición. |
| QR y Code 128 | [Generar símbolos](../Sources/LabelCore/Codes/CodeSymbol.swift) con módulos enteros y espacio libre alrededor. Esta implementación inserta imágenes PNG y admite UTF-8 para QR y ASCII imprimible para Code 128. | Leer en la imagen final un QR con tildes y un Code 128 con ceros iniciales. Rechazar entradas no representables y advertir si el símbolo es demasiado denso. Comprobar la lectura sobre papel por separado. |
| Formatos térmicos | [Exportar ZPL, TSPL y ESC/POS](FORMATS.md) con orientación explícita. | Reconstruir el mapa de bits sin reutilizar el codificador. Cubrir anchos impares, relleno, cuatro giros y continuidad entre franjas. Guardar nunca inicia una conexión. |
| P11 por BLE | [Búsqueda iniciada por la persona](../Sources/LabelCore/Bluetooth/L11Discovery.swift), selección del candidato y prueba del servicio L11 sin imprimir. | Distinguir dos equipos de igual nombre, manejar permisos denegados y detener la búsqueda. Comprobar que un lienzo personalizado incompatible no llegue a la ruta L11. |
| Envío directo experimental | Una copia a un destino TCP local o una característica BLE especificados, con revisión del formato y del equipo. | Con un transporte simulado, cotejar los bytes con el archivo exportado. Bloquear envíos sin confirmación de compatibilidad, doble envío y reanudación tras un corte. Informar lo que confirmó el transporte. |
| Datos variables | Lectura local de [CSV y TSV](../Sources/LabelCore/VariableData/VariableCSV.swift), [series con prefijo y asignación de valores a textos](../Sources/LabelCore/VariableData/VariableBatch.swift). | Conservar ceros iniciales y caracteres UTF-8. Probar campos entrecomillados, saltos de línea y separadores ambiguos. Informar encabezados duplicados, filas incompletas y desbordes de numeración antes de generar etiquetas. |
| Revisión y exportación de tandas | [Revisión por fila](../Sources/LabelCore/VariableData/VariableReview.swift) y [PDF multipágina](../Sources/LabelCore/VariableData/VariablePDF.swift) con una etiqueta por registro. | Detectar campos vacíos, recortes y superposiciones. Verificar orden, tamaño físico y píxeles de cada página, incluidas las filas en blanco. Cancelar la exportación debe conservar el archivo de destino anterior. |

**Límite de una tanda.** El [núcleo de datos variables](../Sources/LabelCore/VariableData/VariableBatch.swift) admite hasta 5.000 registros y limita el total de píxeles por pasada. Con un lienzo de 2.048 × 2.048 px, el máximo baja a 64 registros. Al cambiar el tamaño, comprobá el límite antes de iniciar la revisión. La [prueba de capacidad](../Tests/LabelCoreTests/VariableDataBatchTests.swift) cubre el último valor válido y el siguiente.

## Qué aportan los editores profesionales

| Flujo documentado | Decisión propuesta para Label Studio |
| --- | --- |
| [NiceLabel Desktop Designer][nice-setup] configura impresora, soporte, unidades, márgenes y distribución. [Label LIVE][live-size] explica el impacto del tamaño de papel definido en el controlador. | Mostrar juntas las medidas del diseño y del papel. Antes de imprimir, explicar qué borde queda afuera y qué ajuste lo corrige. |
| [BarTender Designer][bt-layers] distingue bloqueo de edición, visibilidad en pantalla y salida impresa. | Mostrar en la vista previa final exactamente qué capas se imprimen. El bloqueo de un objeto solo afecta la edición. |
| [P-touch Editor 6][bro-csv] vincula campos de una tabla con texto y códigos. [NiceLabel][nice-variables] incorpora reglas de entrada, fechas y contadores. | Usar una misma columna en varios objetos y validar el resultado de cada fila. Mantener como texto los identificadores con ceros iniciales. |
| [Label LIVE][live-rows] permite elegir filas, intervalos y una columna de cantidades. [BarTender Print Station][bt-print] distingue los números de serie de las copias idénticas. | Mostrar un resumen de filas, valores distintos y etiquetas físicas antes de iniciar una tanda. |
| [BarTender Cloud][bt-reprint] permite reimprimir unidades concretas desde el historial. | Ofrecer recuperación local por ítem, con confirmación manual si el resultado original es incierto. |
| [Avery Design & Print][avery-positions] permite elegir posiciones de una hoja y [combinar datos con QR o barras][avery-merge]. | Incorporar hojas parcialmente usadas como modalidad de PDF y macOS. Mantener el flujo de rollo con una etiqueta por avance. |

[nice-setup]: https://help.nicelabel.com/hc/en-001/articles/4403719459473-New-Label-Setup-Wizard
[live-size]: https://label.live/faqs/printing/why-is-my-label-printing-too-small-or-too-large
[bt-layers]: https://help.seagullscientific.com/2021/en/content/Toolbox_Layers_Pane.htm
[bro-csv]: https://download.brother.com/pub/com/p-touch6-help/en-US/help/database_linkage/definition_and_sample/definition_and_sample.html
[nice-variables]: https://help.nicelabel.com/hc/en-001/articles/4402152654097-Variables
[live-rows]: https://label.live/faqs/data/how-can-i-select-rows-to-print
[bt-print]: https://help.seagullscientific.com/11.4/en/Subsystems/Print%20Station/Content/PrintDocumentDialog.htm
[bt-reprint]: https://help.seagullscientific.com/bartendercloud/help/en/Content/AcctMgmt_PrintHistory_ReprintItems.htm
[avery-positions]: https://www.avery.com/help/article/to-print-specific-labels-or-cards-print-range-print-options
[avery-merge]: https://www.avery.com/help/article/qr-and-barcode-merge

## Propuestas adicionales, en orden de prioridad

### P0 · Evitar papel desperdiciado y copias duplicadas

1. **Mostrar qué va a salir.** Reunir en la revisión final destino, modelo o cola, tamaño físico, orientación, área imprimible, cantidad y posibles recortes. Si el controlador cambia el papel, recalcular antes de aceptar. Conservar perfiles por impresora y material, con una prueba de calibración opcional que avise cuánto papel usa.
2. **Separar las etapas del trabajo.** Guardar el estado por destino y por copia. Diferenciar archivo generado, cola aceptada, bytes entregados, respuesta del equipo y resultado incierto. Al reabrir tras un corte, mostrar qué se sabe y ofrecer revisar el papel. No reenviar sin intervención.
3. **Completar las pruebas en papel.** Empezar con la inspección pendiente de la P11. Después probar una Brother QL-820NWB por AirPrint y USB, y una DYMO 550 o Phomemo M220 por USB. La Brother permite comparar las dos vías manteniendo modelo y rollo. La segunda familia permite contrastar controladores.

**Criterio de cierre.** Recorrer con teclado y VoiceOver el flujo desde abrir un diseño hasta imprimir o cancelar. Con un papel demasiado chico, identificar el borde afectado sin enviar. Con una desconexión simulada después del primer fragmento, comprobar que no se genera otro trabajo. Registrar cada prueba física mediante el [procedimiento de verificación](COMPATIBILITY.md#cómo-sumar-un-equipo). Publicar únicamente los resultados obtenidos para cada combinación.

### P1 · Preparar tandas con datos confiables

1. **Códigos editables vinculados a datos.** Conservar tipo de símbolo, contenido y opciones además de la representación gráfica. Regenerar al cambiar el valor o la resolución. Mantener legibles los diseños que contienen códigos guardados como imagen. Permitir que una sola columna alimente un texto y su código.
2. **Elegir filas y cantidades.** Ampliar la revisión y el PDF de la tanda con intervalos, exclusiones, columna de cantidad y copias por número. Validar duplicados cuando la clave deba ser única, símbolos demasiado grandes y cantidad total. Ir directamente a la fila y al objeto con error. Mostrar el orden de las copias en el PDF.
3. **Recuperar una tanda.** Fijar los datos y la numeración al aprobarla. Distinguir lo pendiente de lo enviado con resultado incierto. Reimprimir un ítem elegido conserva su número y registra la relación con el intento anterior. La plantilla compartida no debe arrastrar el archivo de datos ni el historial.

**Prueba de aceptación.** Con tres registros ficticios `0007`, `0008` y `0009` y cantidades 2, 1 y 3, el resumen debe indicar tres registros y seis etiquetas. El PDF debe conservar ese orden, los ceros y los mismos valores en texto y código. Si se interrumpe el envío de la cuarta tras confirmar las tres primeras, quedan tres confirmadas, una incierta y dos pendientes. Reabrir no debe imprimir ninguna. Al elegir la cuarta, se debe conservar `0009`.

#### Tamaño de un QR en la P11

Un QR estándar de [versión 1][qr-version] tiene 21 módulos por lado. Con [cuatro módulos libres en cada borde][qr-margin] ocupa 29. A cuatro puntos de impresión por módulo, [recomendación de DENSO WAVE para ganar estabilidad][qr-module], hacen falta **116 × 116 puntos**. El perfil de 96 puntos de alto admite 87 × 87 a tres puntos por módulo si hay espacio libre. Es un caso para advertir y probar en papel. Nunca reducir el margen para hacerlo entrar.

La lectura digital permite comparar el contenido. Para declarar calidad de impresión se necesita un procedimiento de verificación del símbolo impreso. GS1 publica guías distintas para [códigos lineales][gs1-linear] y [bidimensionales][gs1-2d].

[qr-version]: https://www.qrcode.com/en/about/version.html
[qr-margin]: https://www.qrcode.com/en/howto/code.html
[qr-module]: https://www.qrcode.com/en/howto/cell.html
[gs1-linear]: https://www.gs1.org/docs/barcodes/GS1_Bar_Code_Verification.pdf#page=18
[gs1-2d]: https://www.gs1.org/docs/barcodes/2D_Barcode_Verification_Process_Implementation_Guideline.pdf#page=21

### P2 · Ampliar los formatos y las vías de impresión

| Propuesta | Cuándo conviene hacerla | Prueba para aceptarla |
| --- | --- | --- |
| Plantillas reutilizables con grupos, objetos bloqueados y campos de fecha o lote | Después de definir cómo se guardan los campos variables y cómo migran los diseños anteriores. | Editar solo los campos habilitados, deshacer, guardar y reabrir. Ni las guías ni las marcas de edición aparecen en el PDF. |
| Hojas A4 y Carta | Cuando las tandas por fila puedan generar páginas repetibles. | Definir filas, columnas, paso horizontal y vertical, márgenes y celdas ocupadas. Una selección que cruza de página conserva el orden sin imprimir sobre una posición excluida. |
| GS1-128 y otras simbologías según el uso | Cuando exista un caso que defina los datos y las reglas aplicables. [GS1-128 exige FNC1 e identificadores de aplicación][gs1-128]. | Contrastar cadenas válidas y erróneas con los [recursos de sintaxis de GS1][gs1-syntax]. Verificar longitudes, separadores de campos variables y dígitos de control cuando correspondan. No presentar Code 128 común como GS1-128. |
| Cliente IPP propio | Si una cola de macOS comprobada impide consultar el material o seguir el trabajo y el servicio lo ofrece por IPP. | Simular un servicio que rechaza PDF, otro que sustituye papel y otro que termina con errores. Detectar cada caso y ofrecer una vía compatible sin duplicar trabajos. |
| Nuevos perfiles directos | Si hay una ventaja medible frente a la cola, documentación de la variante, términos de uso compatibles y acceso a una unidad para ensayar. | Empezar con ZD421 en ZPL, DA210 en TSPL y TM-T20III en ESC/POS para recibos. Verificar por separado el archivo, el transporte y la salida física. En la DA210, la conexión USB requiere una vía de entrega comprobada. |

[gs1-128]: https://support.gs1.org/support/solutions/articles/43000734455/
[gs1-syntax]: https://ref.gs1.org/tools/gs1-barcode-syntax-resource/user-guide/

Quedan para investigación el acceso directo por USB, Bluetooth clásico SPP y protocolos propietarios de equipos móviles sin interfaz documentada para Mac. Para cambiar su prioridad, aportá el modelo y variante, una fuente primaria, el problema que no resuelve la cola actual y un resultado reproducible sin datos personales. La [revisión de SDK y distribución](COMPATIBILITY.md#sdk-y-distribución-del-proyecto) se hace antes de incorporar dependencias.
