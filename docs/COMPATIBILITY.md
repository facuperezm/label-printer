# Compatibilidad de impresión

**Label Studio para macOS 14 o posterior · Revisión del 13 de diciembre de 2026**

[Evidencia](#qué-se-comprobó-en-label-studio) · [Modelos](#matriz-por-modelo) · [Conexiones](#cómo-llega-el-trabajo-a-la-impresora) · [API](#puntos-de-integración-en-swift) · [Formatos](#qué-contiene-cada-archivo-térmico) · [Licencias](#sdk-y-distribución-del-proyecto) · [Sumar un equipo](#cómo-sumar-un-equipo)

Para elegir una salida, empezá por el modelo exacto, el rollo y la conexión disponible. Una misma impresora puede funcionar con el controlador de macOS por USB y requerir otro protocolo por Bluetooth.

- **Si la impresora ya figura en Ajustes del Sistema**, elegí **Impresoras del Mac** en el editor. Elegí el papel que corresponde al rollo, una página por hoja y escala del 100 %. Si falta el tamaño correcto, revisá el controlador antes de cambiar el diseño. [Apple explica cómo agregar una impresora por USB o red][apple-printers].
- **Si tenés una P11 compatible con L11**, consultá el [registro de la conexión BLE y del trabajo L11](P11.md). Empezá con el perfil de 228 × 96 px y una copia. El perfil corto necesita otra prueba de avance.
- **Si conocés el lenguaje de la impresora**, podés preparar un archivo para ese lenguaje. Exportarlo no envía nada. Si desconocés el protocolo, conservá el diseño y usá PDF a tamaño físico. Evitá enviar archivos binarios para averiguar qué acepta el equipo.

## Qué se comprobó en Label Studio

Cada resultado vale para **modelo y variante × firmware × vía de salida × configuración de papel**. La documentación del fabricante indica qué conviene probar. Las columnas siguientes registran evidencias distintas e independientes.

| Caso | Laboratorio sin impresora | Equipo real | Papel inspeccionado |
| --- | --- | --- | --- |
| P11, BLE, L11, precortado, 228 × 96 px | Orientación, umbral, bloques y flujo simulado | Una unidad respondió `AA` por `FF01` a tres trabajos separados de 2.769 bytes, una copia cada uno | Sin registro de inspección de estas tres pruebas |
| P11, 176 × 96 px o varias copias | [Cabecera corta](../Tests/LabelCoreTests/L11JobTests.swift) y [copias con sesiones simuladas](../Tests/LabelCoreTests/PrintQueueTests.swift), en pruebas separadas | Falta registrar cada caso | Pendiente |
| PDF y panel de macOS, con lienzos personalizados | [Página, medidas y píxeles](../Tests/LabelStudioTests/SystemPrintPDFTests.swift), [área útil](../Tests/LabelStudioTests/SystemPrintLayoutTests.swift) y [cancelación simulada](../Tests/LabelStudioTests/SystemPrintServiceTests.swift) | Sin prueba de cola física documentada | Pendiente |
| QR y Code 128 | [Lectura digital con Vision](../Tests/LabelCoreTests/CodeSymbolTests.swift) sobre el mapa final, incluidas tildes en QR y ceros iniciales en Code 128 | Sin prueba con lector sobre papel | Pendiente |
| Archivos ZPL, TSPL y ESC/POS | [Decodificación independiente](../Tests/LabelCoreTests/ThermalFormatTests.swift) y comparación por píxel, hasta 2.048 × 2.048 px | Sin prueba de intérprete documentada | Pendiente |
| Envío directo experimental por TCP o BLE | [Destinos ficticios y equivalencia con el archivo térmico](../Tests/LabelCoreTests/DirectPrintJobTests.swift). [Sesiones simuladas](../Tests/LabelCoreTests/DirectPrintSessionTests.swift) con pausas, búfer lleno, cancelación y eventos tardíos | Sin prueba documentada | Pendiente |
| Cliente IPP propio, USB directo y SPP | Propuestas sujetas a un caso de uso y documentación por modelo | Sin prueba documentada | Pendiente |

El [registro de la P11](P11.md) proviene de una versión de prueba. La respuesta acredita intercambio con esa unidad. Quedan por medir escala, orientación y avance. El ancho de 96 puntos corresponde al perfil ensayado. La resolución de aproximadamente 203 ppp y el adhesivo de aproximadamente 30 × 14 mm son estimaciones. Los ajustes de centrado de ese rollo tampoco se trasladan a otro equipo.

**Si el resultado es incierto, revisá el papel y la cola antes de volver a imprimir.** Un envío parcial, una desconexión o una cancelación tardía pueden dejar una etiqueta ya impresa. Detené la tanda y evitá repetir el trabajo automáticamente.

## Cómo llega el trabajo a la impresora

| Vía | Qué se le entrega | Qué hay que comprobar |
| --- | --- | --- |
| Cola de macOS por USB | Una vista paginada con [`NSPrintOperation`][appkit]. macOS y el controlador preparan los datos del dispositivo. | Cable de datos, cola del modelo correcto, versión del controlador, rollo y área imprimible. Un conector de carga o un puerto USB *host* para accesorios no alcanza. |
| Cola de macOS por Wi-Fi o Ethernet | La misma vista. Se puede usar AirPrint si el equipo lo ofrece, o una cola compatible configurada en el sistema. | Que macOS encuentre el servicio y ofrezca el papel adecuado. Wi-Fi identifica el enlace. [AirPrint busca impresoras IPP compatibles con Universal Raster Format][airprint]. Encontrar un servicio IPP por sí solo no acredita AirPrint. |
| IPP o IPPS desde la app | Una operación IPP con un formato de documento anunciado por ese servicio. | URI y capacidades de esa cola, formato, resolución, papel, márgenes, estado y autenticación. Preferir IPPS con identidad del servidor validada si está disponible. |
| TCP directo, también llamado AppSocket | Los bytes del lenguaje seleccionado para el modelo. [CUPS documenta el puerto habitual 9100 y la falta de protección del protocolo][cups]. | Equipo y puerto elegidos explícitamente, red de confianza y lenguaje activo. El servicio puede estar [deshabilitado según la configuración o región][z-port]. Nunca probar protocolos sucesivos ni degradar una conexión segura en silencio. |
| USB directo | Datos específicos para una interfaz y sus canales de entrada y salida. [`IOUSBHostInterface`][usb] ofrece acceso a esos canales. | Descriptores, interfaz disponible, tipo de transferencia, estado y convivencia con el controlador. Evitar tomar una interfaz que ya usa la cola. [IPP sobre USB][ipp-usb] requiere soporte específico. |
| Bluetooth clásico con [perfil serie SPP][spp] | Flujo de bytes por un [canal RFCOMM][rfcomm] anunciado por el equipo. | Perfil de impresión o serie, emparejamiento, canal obtenido del servicio, control de flujo, lenguaje y respuesta. Verificar cada variante aunque el modelo también anuncie BLE. |
| Bluetooth Low Energy (BLE) con GATT | Escrituras y notificaciones de [servicios y características de Core Bluetooth][ble]. | Identidad de servicio, propiedades, suscripciones, longitud máxima de escritura, disponibilidad del búfer y control de flujo propio del modelo. El nombre del anuncio solo sirve para elegir un candidato. |

### Tres decisiones para la integración

1. **Tamaño físico.** El lienzo mide píxeles. El papel mide milímetros y el PDF usa puntos tipográficos (`mm × 72 / 25,4`). Para salida térmica 1 a 1 usá la densidad real de cada eje del cabezal. Por ejemplo, 228 × 96 px a 8 puntos/mm ocupan 28,5 × 12 mm. El ancho del rollo, el adhesivo, la separación y el área útil se miden por separado. En macOS recalculá [`imageablePageBounds`][bounds] después de elegir impresora, papel y orientación. Controlá la escala aparte.
2. **Capacidades IPP.** Para un futuro cliente propio, seguí la [guía del PWG][ipp-guide]. Obtené la URI del servicio configurado o anunciado por DNS-SD.
   - Consultá `Get-Printer-Attributes` y leé `document-format-supported`. [IPP Everywhere][everywhere] exige PWG Raster y recomienda PDF. Enviá PDF directo solo si se anuncia `application/pdf`.
   - Repetí la consulta para el `document-format` elegido. Compará `printer-resolution-supported`, `copies-supported`, `media-supported` y, si existen, `media-col-database` y `media-col-ready`. Diferenciá el papel admitido del cargado.
   - [`Validate-Job`][validate] comprueba atributos sin crear un trabajo ni analizar el documento. Si el tamaño es crítico, pedí [`ipp-attribute-fidelity=true`][fidelity] al validar y crear el trabajo para que se rechacen atributos de plantilla incompatibles. Esto tampoco verifica la escala sobre el papel.
   - Revisá sustituciones y seguí [`job-state` junto con `job-state-reasons`][ipp-state]. Incluso un trabajo terminado puede incluir errores.
3. **Alcance de la respuesta.** En TCP, [`NWConnection`][nw] permite conectar con un destino y puerto definidos. [`contentProcessed`][nw-send] informa que la pila de red procesó los datos. En BLE, una [escritura sin respuesta][ble-write] tampoco garantiza recepción. Reservá «Respondió el equipo» para una respuesta documentada y asociada a ese trabajo. Separá «Archivo guardado», «Recibido por macOS», «Enviado, sin confirmación» y «Resultado desconocido».

### Puntos de integración en Swift

- **Cola y PDF individual.** En la app, [`SystemPrintLabel`](../Sources/LabelStudio/SystemPrinting/SystemPrintLabel.swift) conserva la imagen y sus [medidas físicas](../Sources/LabelStudio/SystemPrinting/SystemPrintSettings.swift), de 1 a 500 mm por eje. [`SystemPrintService`](../Sources/LabelStudio/SystemPrinting/SystemPrintService.swift) ofrece `printLabel(_:copies:on:)` y `exportPDF(_:name:on:)`. El resultado `.submitted` indica que macOS recibió el trabajo.
- **Envío directo experimental.** [`DirectPrintLabel(bitmap:orientation:)` y `DirectPrintJob(label:format:destination:)`](../Sources/LabelCore/DirectPrint/DirectPrintJob.swift) preparan una copia inmutable sin abrir una conexión. Creá una [`DirectPrintSession(job:)`](../Sources/LabelCore/DirectPrint/DirectPrintSession.swift) por revisión y llamá a `send(compatibilityChecked:)` solo tras confirmar el destino y el formato. La fase `.delivered` marca el fin del transporte. Ante un corte, `submitted` puede incluir bytes cuyo procesamiento se desconoce.
- **P11.** Usá [`PrintQueue`](../Sources/LabelCore/Printing/PrintQueue.swift) con un trabajo L11. El canal BLE genérico carece de la negociación, los créditos y las respuestas de este perfil.

En la vía directa, TCP requiere una IPv4 privada o de enlace local en la misma subred y el puerto de impresión que indique el fabricante. BLE requiere nombre anunciado, servicio, característica, modalidad y ritmo de escritura. Usá esta vía únicamente si el fabricante especifica que **ese canal acepta ese lenguaje como flujo de bytes**. Un permiso de escritura GATT no demuestra que el intérprete reciba los datos sin encabezados ni control de flujo propios.

La búsqueda y el acceso directo deben partir de una acción explícita. Para Bluetooth, explicá el uso con [`NSBluetoothAlwaysUsageDescription`][bt-usage]. Desde macOS 15, el acceso directo a la red local está sujeto a [privacidad de red local][tn3179]. Incluí `NSLocalNetworkUsageDescription` y, si se buscan o publican servicios Bonjour específicos, declaralos en `NSBonjourServices`. Si se usa [App Sandbox][sandbox], revisá por separado los permisos de impresión, cliente de red, USB y Bluetooth según las rutas efectivas. Diseñar y guardar un archivo debe seguir siendo posible sin esos accesos.

[apple-printers]: https://support.apple.com/es-lamr/guide/mac-help/mh14004/mac
[airprint]: https://support.apple.com/es-mx/guide/deployment/dep3b4cf515/web
[appkit]: https://developer.apple.com/documentation/appkit/nsprintoperation
[bounds]: https://developer.apple.com/documentation/appkit/nsprintinfo/imageablepagebounds
[cups]: https://openprinting.github.io/cups/doc/network.html
[z-port]: https://techdocs.zebra.com/link-os/latest/pc/content/v2155569/command_line
[usb]: https://developer.apple.com/documentation/iousbhost/iousbhostinterface
[ipp-usb]: https://www.pwg.org/ipp/evefaq.html
[spp]: https://www.bluetooth.com/specifications/specs/serial-port-profile-1-2/
[rfcomm]: https://developer.apple.com/documentation/iobluetooth/iobluetoothrfcommchannel
[ble]: https://developer.apple.com/documentation/corebluetooth/cbperipheral
[ble-write]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/writevalue%28_%3Afor%3Atype%3A%29
[everywhere]: https://www.pwg.org/ipp/everywhere.html
[validate]: https://www.rfc-editor.org/rfc/rfc8011.html#section-4.2.3
[fidelity]: https://www.rfc-editor.org/rfc/rfc8011.html#appendix-C.1
[ipp-state]: https://www.rfc-editor.org/rfc/rfc8011.html#section-5.3.7
[ipp-guide]: https://www.pwg.org/ipp/ippguide.html
[nw]: https://developer.apple.com/documentation/network/nwconnection
[nw-send]: https://developer.apple.com/documentation/network/nwconnection/sendcompletion
[bt-usage]: https://developer.apple.com/documentation/bundleresources/information-property-list/nsbluetoothalwaysusagedescription
[tn3179]: https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy
[sandbox]: https://developer.apple.com/documentation/xcode/configuring-the-macos-app-sandbox

## Matriz por modelo

Salvo la respuesta de la P11 registrada arriba, estas filas son **candidatas a verificación física**. Los enlaces llevan a fichas, manuales y páginas de soporte de los fabricantes. Un controlador publicado para Mac requiere confirmar versión de macOS, arquitectura y disponibilidad de la cola en otras aplicaciones.

| Modelo o variante | Evidencia del fabricante | Primera prueba propuesta y límite |
| --- | --- | --- |
| **Marklife P11** | [Marklife describe su aplicación Bluetooth][marklife]. La identificación L11 y los mensajes de control provienen de la [prueba del proyecto](P11.md). | BLE, rollo precortado de referencia. Verificar el servicio y ambas suscripciones antes de escribir. Medir el papel. No extender el perfil a otro modelo por nombre, carcasa o parecido con ESC/POS. |
| **Zebra ZD421** | [ZPL II y EPL2, USB, 203 ppp y opción de 300 ppp][z-spec]. Ethernet y radio inalámbrica dependen de la configuración. Zebra destaca BLE para configurar el equipo. | Cola USB con [CUPS en Mac][z-mac] o archivo ZPL con el intérprete correcto. Para TCP, verificar módulo y puerto activos. Probar por separado resolución, origen, separación y marca negra. La presencia de BLE no habilita L11. |
| **TSC DA210** | [203 ppp, USB y TSPL-EZD][tsc-model]. Hay [descargas para la serie DA][tsc-da]. | Verificar controlador Mac y TSPL con un patrón de polaridad conocida. No heredar las opciones de red de la DA220 ni dar por completa una emulación ZPL. |
| **Brother QL-820NWB** | [USB, Wi-Fi, Ethernet, AirPrint y Bluetooth clásico con SPP][bro-model]. El [índice de manuales][bro-manual] separa Raster, ESC/P y P-touch Template. | Empezar por AirPrint o USB con un rollo DK conocido. En [Raster][bro-raster], para el rollo continuo de 62 mm hay 696 puntos útiles dentro de una línea de 720. Verificar márgenes, estado del rollo y corte. Tratar rojo/negro y la variante con sufijo «c» como casos aparte. |
| **DYMO LabelWriter 450** | La [referencia de la serie 450][dy-450] define comandos y datos por línea. | Cola USB con el [software para Mac compatible][dy-drivers]. Verificar formato del rollo, inicio de etiqueta y avance. En Twin Turbo verificar también la selección de rollo. |
| **DYMO LabelWriter 550, 550 Turbo y 5XL** | [USB en la serie y Ethernet en 550 Turbo y 5XL][dy-guide]. La serie exige etiquetas DYMO LW auténticas. El [protocolo 550][dy-550] delimita el trabajo y numera las etiquetas. | Probar cada variante con su cola y un rollo reconocido. Registrar tamaño detectado y error de consumible. El codificador de la serie 450 no es intercambiable con el de la 550. |
| **Epson TM-T20III** | Impresora de recibos. La [guía técnica][ep-tm] especifica 576 o 420 puntos útiles en modo estándar para papel de 80 o 58 mm. El modo de 42 columnas cambia ese ancho. | Probar un gráfico ESC/POS en rollo continuo y contrastar con la [lista de órdenes del modelo][ep-cmd]. No asumir detección de separación, corte automático ni posicionamiento sobre etiquetas precortadas. |
| **Epson LabelWorks LW-PX800** | Epson la incluye entre los equipos con [software y controlador para Mac][ep-lw]. | Verificar si el controlador ofrece una cola utilizable desde otra app, el ancho de cinta y los márgenes de corte. La guía de las TM no acredita ESC/POS en LabelWorks. |
| **NIIMBOT B1** | [Bluetooth y USB][nii-b1]. La [aplicación de Mac sin controlador][nii-mac] incluye la serie B1. | Confirmar si hay cola accesible a terceros o SDK para la variante concreta. Una app para Mac no demuestra AirPrint ni un controlador del sistema. |
| **NIIMBOT D11 de 300 ppp** | La [ficha de esta variante][nii-d11] especifica Bluetooth desde el teléfono y excluye computadora y tableta. | Mantener la salida directa fuera de soporte hasta contar con una vía documentada. No trasladar la compatibilidad de la serie B1. |
| **Phomemo M110 y M220** | El fabricante [explica cómo agregar la cola USB en Mac][pho-mac]. Para la [M220][pho-m220] distingue USB de datos en escritorio y Print Master por Bluetooth en el celular. | Probar la cola del modelo y la versión del controlador, tamaño, márgenes y avance. Una prueba USB no valida Bluetooth. |
| **Phomemo D30** | La [ficha de la D30][pho-d30] describe Print Master móvil y un cable de carga USB. | Falta evidencia de una cola para Mac o un protocolo directo autorizado para esta variante. No extrapolar el procedimiento de la M220. |

[marklife]: https://apps.apple.com/us/app/marklife/id1540535142
[z-spec]: https://www.zebra.com/content/dam/zebra_dam/en/tech-specs/zd421-tech-specs-en-us.pdf
[z-mac]: https://support.zebra.com/article/000012134
[tsc-model]: https://emea.tscprinters.com/en/product-comparison?skus=DA210
[tsc-da]: https://apac.tscprinters.com/en/products/da-series-4-inch-performance-desktop-printers
[bro-model]: https://www.brother-usa.com/p/thermal-printers-labelers/QL820NWB?pid=QL820NWB
[bro-manual]: https://support.brother.com/g/b/manualtop.aspx?c=us&lang=en&prod=lpql820nwbeus
[bro-raster]: https://download.brother.com/welcome/docp100278/cv_ql800_eng_raster_101.pdf
[dy-drivers]: https://www.dymo.com/user-guide.html
[dy-450]: https://download.dymo.com/dymo/technical-data-sheets/LW%20450%20Series%20Technical%20Reference.pdf
[dy-guide]: https://download.dymo.com/dymo/user-guides/LabelWriter/LW550Series/LW550_UserGuide.en.pdf
[dy-550]: https://download.dymo.com/dymo/user-guides/LabelWriter/LW550Series/LW%20550%20Technical%20Reference.pdf
[ep-tm]: https://files.support.epson.com/pdf/pos/bulk/tm-t20iii_trg_en_reva.pdf#page=77
[ep-cmd]: https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/tmt20iii.html
[ep-lw]: https://labelworks.epson.com/pages/downloads
[nii-b1]: https://www.niimbot.com/us/products/niimbot-b1-food-label-printer
[nii-mac]: https://www.niimbot.com/us/downloadCenter?hideCategoryList=true&showDetail=true&system=macOS
[nii-d11]: https://www.niimbot.com/us/products/niimbot-d11-300dpi-thermal-label-maker-portable-bluetooth-for-home-school-office
[pho-mac]: https://help.phomemo.com/portal/en/kb/articles/how-to-connect-with-mac
[pho-m220]: https://phomemo.com/products/m220-label-maker
[pho-d30]: https://phomemo.com/products/d30-label-maker

## Qué contiene cada archivo térmico

La [salida de `LabelRenderer.render(_:roll:)`](../Sources/LabelCore/Rendering/LabelRenderer.swift) contiene el mapa de bits de la vista previa. [`ThermalRaster(bitmap:orientation:)`](../Sources/LabelCore/Formats/ThermalRaster.swift) aplica el giro elegido y `data(for:)` arma una etiqueta. Cada fila ocupa `⌈ancho / 8⌉` bytes. Los bits sobrantes del último byte quedan en blanco. Para macOS y PDF se parte del mapa original, sin el giro de L11. La [guía de formatos](FORMATS.md) detalla la codificación y las pruebas de cada exportador.

| Formato | Qué hace el codificador | Qué falta validar en el equipo |
| --- | --- | --- |
| [ZPL II, `^GF`][z-gf] | Emite hexadecimal con `^GFA`. Divide por filas enteras en campos de hasta 99.999 bytes de imagen dentro de una sola etiqueta. | Lenguaje activo, ancho, largo, origen y memoria. El rollo debe estar configurado. Comprobar que las franjas se toquen sin duplicar filas. |
| [TSPL/TSPL2, `BITMAP`][tspl] | Define tamaño en mm según resolución, limpia el búfer y escribe imagen binaria en modo de reemplazo. Ancho en bytes y alto en puntos. El codificador invierte la polaridad respecto de ZPL. | Densidad real, orientación, relleno y sensor del rollo. Elegir otra resolución modifica `SIZE`, sin agregar detalle al mapa. Conservar los datos binarios intactos. |
| [ESC/POS gráfico][ep-112] | `GS ( L` almacena la imagen con la función 112 y la imprime con la [función 50][ep-50]. El campo de longitud admite 65.535 bytes, incluidos 10 de parámetros en la función 112. | Funciones, tamaño de búfer, ancho útil y continuidad del avance entre bloques. El máximo del protocolo puede superar el del modelo. |
| [ESC/POS clásico][ep-legacy] | `GS v 0` lleva ancho en bytes y alto en filas. Epson lo marca obsoleto. | Habilitar solo si el modelo lo admite. Ninguna de las dos variantes de archivo solicita corte ni calibración. |
| [L11 por BLE](P11.md) | [`L11Job`](../Sources/LabelCore/Printing/L11Job.swift) gira el diseño 90° en sentido horario y agrega preámbulo y fin propios del perfil. [`L11Transfer`](../Sources/LabelCore/Bluetooth/L11Transfer.swift) administra fragmentos, créditos y espera de respuesta. | Validar las características y el rollo antes de enviar. Una cabecera parecida a `GS v 0` no demuestra compatibilidad ESC/POS. |

**Imágenes en ESC/POS.** Epson advierte que algunas secuencias de píxeles pueden interpretarse como [órdenes en tiempo real][ep-rt]. El codificador rechaza de forma preventiva las coincidencias que reconoce en ambas variantes. Si aparece `ThermalFormatError.realTimeCommandInRaster`, conservá el diseño y elegí otra salida que el equipo admita.

**Caso de control.** A 8 puntos/mm, una etiqueta de 100 × 150 mm usa 800 × 1.200 puntos. Son 100 bytes por fila y 120.000 en total. Para ZPL se esperan dos campos de 999 y 201 filas dentro de un único trabajo. Para ESC/POS gráfico son dos bloques de 655 y 545 filas. Sirve para probar la división de archivos en memoria. La TM-T20III de la matriz, por ejemplo, no tiene 800 puntos de ancho útil. El límite de 32 a 2.048 px por eje del [lienzo](../Sources/LabelCore/Rendering/Bitmap.swift) corresponde al editor. Cada salida debe controlar su propio ancho y largo, incluso después de girar.

[z-gf]: https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-gf.html
[tspl]: https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=85
[ep-112]: https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl_fn112.html
[ep-50]: https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl_fn50.html
[ep-legacy]: https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lv_0.html
[ep-rt]: https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/realtime_commands.html

## SDK y distribución del proyecto

La [licencia MIT del proyecto](../LICENSE) cubre su código. Los manuales, controladores y kits de desarrollo de terceros tienen sus propias condiciones. La vía preferida es usar las API del sistema, dejar que cada persona instale el controlador oficial si lo necesita y mantener separada la generación de archivos.

Antes de incorporar un SDK, identificá la versión, plataformas, arquitecturas, derechos sobre ejemplos, bibliotecas y manuales, avisos obligatorios y condiciones de redistribución de fuentes y binarios. Una descarga gratuita o una muestra pública no resuelven esos permisos. Para el [paquete universal de macOS](RELEASE.md), comprobá además que cualquier biblioteca incluida funcione tanto en Apple Silicon como en Intel.

| Proveedor | Evidencia y decisión para Label Studio |
| --- | --- |
| Zebra | [Link-OS][z-sdk] ofrece, entre otras, API Java de escritorio y Objective-C para iOS. La [licencia incluida en los ejemplos, secciones 1 y 3][z-lic] distingue el software asociado al hardware del independiente. Para el primero limita el uso a equipos Zebra, condiciona la distribución de ejemplos en código objeto y exige mantener las bibliotecas de ejecución en su forma original. También restringe combinaciones con licencias de tipo *copyleft*. Mantener ZPL propio y revisar el paquete concreto antes de incorporar material del SDK. |
| TSC | Las [descargas de TSC][tsc-download] separan controlador y herramientas. El [manual de programación, página 2][tsc-terms] restringe el uso y la reproducción de su contenido. Enlazar la fuente y revisar las condiciones aplicables antes de publicar material derivado o incluir binarios. |
| Brother | El [portal de desarrollo][bro-dev] distingue b-PAC para Windows y SDK móviles. El [manual Raster, página 3][bro-raster] limita el uso y la redistribución de la documentación. Enlazarlo sin copiarlo. Verificar por separado los términos de cualquier SDK y su destino macOS. |
| DYMO | El [SDK Swift][dy-sdk] figura como beta para iOS y [excluye impresoras USB][dy-swift]. La [licencia MIT del repositorio][dy-license] exige conservar los avisos correspondientes. No extenderla a DYMO Connect, sus controladores ni todas las dependencias binarias. Priorizar la cola de Mac. |
| Epson | [ePOS SDK][ep-sdk] diferencia aplicaciones móviles y web. Su disponibilidad no acredita un paquete Swift para macOS. El [acuerdo general de las descargas de Epson EE. UU.][ep-license] limita la redistribución a terceros y distingue componentes con licencia propia. Verificar región y acuerdo específico antes de incluir archivos. |
| NIIMBOT y Phomemo | [NIIMBOT][nii-sdk] ofrece kits mediante su canal de desarrollo y [Phomemo][pho-sdk] ofrece integración por acuerdo comercial. Para cada uno quedan por confirmar modelos, versión nativa de Mac, funcionamiento sin cuenta ni conexión y autorización para distribuir en un proyecto abierto. |
| Marklife | El [catálogo de controladores][mk-drivers] y la descripción de la app no establecen un SDK público redistribuible ni una especificación L11 para la P11. Conservar la procedencia experimental del perfil. |

[z-sdk]: https://techdocs.zebra.com/link-os/
[z-lic]: https://github.com/ZebraDevs/Zebra-Printer-Samples#linkos_sdk-license
[tsc-download]: https://usca.tscprinters.com/en/downloads
[tsc-terms]: https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=2
[bro-dev]: https://developerprogram.brother-usa.com/sdk-download
[dy-sdk]: https://www.dymo.com/online-support-sdk.html
[dy-swift]: https://github.com/dymosoftware/DCD-SDK-Swift-Sample
[dy-license]: https://github.com/dymosoftware/DCD-SDK-Swift-Sample/blob/main/LICENSE
[ep-sdk]: https://download4.epson.biz/sec_pubs/pos/reference_en/technology/epson_epos_sdk.html
[ep-license]: https://epson.com/SoftwareLicenseAgreement
[nii-sdk]: https://www.niimbot.com/us/developerWorkOrder
[pho-sdk]: https://phomemo.com/pages/business-collaboration
[mk-drivers]: https://www.marklifeprinter.com/Download.html

## Cómo sumar un equipo

Abrí una fila por combinación. Si falta un dato, escribí «pendiente». Un resultado negativo también sirve para evitar que otra persona repita un ensayo que desperdicia papel.

| Etapa | Procedimiento | Criterio para registrar el resultado |
| --- | --- | --- |
| 1. Documentación | Identificá variante, firmware, interfaz instalada, modo de impresión, densidad, ancho útil, sensor y rollo. Enlazá el manual y la sección. | Marcá **candidato** solo para la vía documentada. Si se busca un envío directo y falta el lenguaje o la interfaz, conservá el caso como investigación. |
| 2. Laboratorio | Sin dispositivos, usá marcas distintas en las cuatro esquinas, trazos de un punto y un ancho que no sea múltiplo de ocho. Decodificá el archivo con una implementación independiente. Para PDF medí la página y volvé a rasterizarla. | **Validado en software** si coinciden todos los píxeles, orientación, relleno y cantidad de páginas a la escala prevista. Simulá cancelación, falta de respuesta y desconexión parcial sin duplicar envíos. |
| 3. Conexión | En un ensayo autorizado, revisá primero el destino y sus capacidades sin entregar una etiqueta. Si la vía no permite consultar estado, dejalo asentado. | **Conexión verificada** con método y alcance, por ejemplo suscripciones activas. Abrir un puerto por sí solo no identifica el lenguaje. |
| 4. Una copia | Confirmá modelo, rollo y consumo de una etiqueta. Usá un patrón asimétrico con marcas a distancias conocidas, un identificador ficticio y, si cabe, un código. Registrá por separado el estado de la cola, los bytes y cualquier respuesta. | **Papel verificado** si sale una sola copia, se conserva el sentido, no faltan marcas y las medidas en ambos ejes están dentro de la tolerancia declarada antes del ensayo. Anotá desvíos en mm, avance y corte. Verificá el dato leído si se incluyó un código. |
| 5. Repetición | Solo después de revisar la primera copia y si se autorizó el consumo, probá tres etiquetas consecutivas distinguibles. Volvé a medir la primera y la última. | **Tanda verificada** para esa ruta si coinciden cantidad y orden, sin duplicados, saltos ni deriva fuera de tolerancia. Si la función admite una sola copia, dejá esta etapa sin aplicar. |

### Ficha para aportar un resultado

Copiá esta tabla y completá la última columna. Si cambia el firmware o el rollo, conservá la ficha anterior y abrí otra.

| Dato | Qué anotar | Resultado |
| --- | --- | --- |
| Entorno | Fecha, revisión de Label Studio, macOS y arquitectura | Pendiente |
| Equipo | Modelo comercial con sufijo, firmware, controlador y versión, referencia del fabricante | Pendiente |
| Vía | Conexión, servicio, lenguaje o formato, modo activo y densidad por eje | Pendiente |
| Material | Tipo de rollo, ancho útil, tamaño del adhesivo y separación en mm, sensor y corte | Pendiente |
| Diseño | Lienzo en px, giro, escala, marcas de referencia y tolerancia previa en mm | Pendiente |
| Laboratorio y conexión | Pruebas de software, capacidades consultadas y respuesta de la cola o del equipo | Pendiente |
| Papel | Copias solicitadas y obtenidas, orden, desvíos por eje en mm, avance, lectura del código y limitaciones | Pendiente |

Usá datos ficticios. Omití nombres de equipos, números de serie, direcciones de red, identificadores de periféricos, nombres de colas, ubicaciones y trazas crudas. Si aportás una imagen, recortala al patrón y quitale los metadatos. [La hoja de ruta](ROADMAP.md) explica cómo se eligen las próximas pruebas.
