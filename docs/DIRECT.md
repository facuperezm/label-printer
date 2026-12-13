# Impresión térmica directa

**Usá esta opción avanzada solo si el manual de tu modelo y firmware indica que el canal elegido acepta el lenguaje como un flujo de bytes RAW.** Que un equipo tenga Bluetooth o un puerto de red no alcanza para saberlo. Si necesitás un controlador, usá **Imprimir con macOS…**. Para una P11 con L11, usá su [conexión específica](P11.md).

## Enviar una etiqueta

1. En el menú de impresión, elegí **Avanzado → Impresión térmica directa…**. La hoja recibe el mapa monocromático de la etiqueta actual. Cada píxel representa un punto del cabezal.
2. Elegí el lenguaje y la variante que figuran en el manual. Revisá el giro, el ancho imprimible, el rollo y los límites de memoria. Para TSPL, elegí también la resolución del cabezal. La app no recorta ni reescala.
3. Indicá una sola impresora por **Red local · TCP** o **Bluetooth LE**. No hay pruebas de conexión, detección de lenguaje ni búsqueda de impresoras en la red.
4. Elegí **Revisar envío**. Comprobá la imagen, el destino, los parámetros y la cantidad de bytes. Hasta acá no hay conexión ni solicitud de permisos. Si algo está mal, elegí **Volver**.
5. Marcá la casilla de verificación del manual y elegí **Enviar 1 copia**. Solo entonces se abre el transporte elegido. El contador de copias del editor no interviene. Al terminar, revisá el papel y cerrá la hoja.

El destino y el trabajo quedan en memoria durante esta operación. La hoja no guarda perfiles, direcciones, archivos ni entradas de historial. No admite archivos RAW externos. El nombre de la etiqueta se usa para identificarla en pantalla y queda fuera de los comandos.

## Qué tiene que admitir la impresora

Se usan los mismos bytes que en la [exportación térmica](FORMATS.md), sin agregar consultas de estado ni comandos de corte o reinicio.

| Elección | Requisito del equipo |
| --- | --- |
| ZPL II | Un formato con [`^GF` en hexadecimal](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-gf.html), origen y papel configurados. Zebra documenta [una etiqueta por defecto](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-pq.html). |
| TSPL/TSPL2 | `SIZE`, `CLS`, [`BITMAP` binario](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=85) y [`PRINT 1,1`](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=49). La resolución elegida define las medidas en mm. |
| ESC/POS gráfico | [`GS ( L`, funciones 112 y 50](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl.html), en modo estándar con la línea y el búfer vacíos. |
| ESC/POS clásico | [`GS v 0`](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lv_0.html) en modo estándar y al inicio de una línea vacía. Epson lo considera obsoleto. |

Algunas impresoras reconocen [órdenes en tiempo real dentro de los datos de imagen](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/realtime_commands.html). Si el codificador detecta una de esas secuencias en ESC/POS, la hoja muestra el motivo y bloquea la creación del trabajo. No se conecta ni elige otro lenguaje por su cuenta.

## Red local por TCP RAW

Ingresá la IPv4 de la impresora y el puerto RAW del manual. El puerto inicial es **9100**, habitual en [AppSocket](https://www.cups.org/doc/network.html#SOCKET) y documentado, por ejemplo, en la [serie TX de TSC](https://fs.tscprinters.com/system/files/tx-200-series_user-maunal_new_en.pdf#page=27). El envío es **sin cifrado ni autenticación del equipo**. Usá una red de confianza y verificá la dirección actual de la impresora.

La dirección debe ser una IPv4 decimal [privada](https://www.rfc-editor.org/rfc/rfc1918.html#section-3) o [de enlace local](https://www.rfc-editor.org/rfc/rfc3927.html#section-2.1) en la misma subred Wi-Fi o Ethernet. No se admiten URLs, nombres DNS, IPv6, redes enrutadas ni destinos públicos. Se consulta la configuración de la Mac para rechazar direcciones propias, de red o de difusión y subredes ambiguas. Se usa una conexión a la IP literal, con origen local, sin búsqueda de puertos. En macOS 15 o posterior puede aparecer el [permiso de red local](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).

Label Studio entrega bloques de hasta 16 KiB a [`NWConnection`](https://developer.apple.com/documentation/network/nwconnection), uno por vez. El último marca [el fin del flujo](https://developer.apple.com/documentation/network/nwconnection/contentcontext/finalmessage). **Datos entregados a TCP** indica que la pila de red de macOS [procesó los datos](https://developer.apple.com/documentation/network/nwconnection/sendcompletion/contentprocessed%28_%3A%29). La app no obtiene un comprobante de impresión.

## Bluetooth LE con GATT transparente

Necesitás el **nombre anunciado exacto**, el **UUID del servicio**, el **UUID de la característica de escritura** y la **modalidad de escritura** del manual. Se aceptan [UUID de 16, 32 o 128 bits](https://developer.apple.com/documentation/corebluetooth/cbuuid/init%28string%3A%29). El servicio debe anunciarse y aceptar los bytes de impresión consecutivos. Un ejemplo de documentación de fabricante es el [servicio de entrada del intérprete de Zebra Link-OS, página 5](https://cpws.zebra.com/cpws/docs/bluetooth/AppNote-BlueToothLE-v4.pdf#page=5). No implica compatibilidad de toda una marca ni una prueba con esos modelos.

La hoja requiere un canal transparente. Quedan fuera Bluetooth clásico SPP, los protocolos con tramas, créditos o negociación propia y los servicios exclusivos de configuración. Si el fabricante exige una app, un SDK o un procedimiento adicional, seguí sus instrucciones.

- Core Bluetooth [filtra por el servicio](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/scanforperipherals%28withservices%3Aoptions%3A%29) y la app compara el nombre del anuncio byte por byte. Ignora nombres recordados o parciales. Si detecta dos identificadores coincidentes durante la búsqueda, se detiene. Espera 1,5 s tras la primera coincidencia para detectar duplicados. Ese plazo no garantiza unicidad ni autentica al equipo.
- Al conectar, se exige una única coincidencia para el servicio y para la característica con la propiedad elegida. No se prueba otra característica ni se cambia de modalidad.
- El máximo inicial es de 20 bytes y la pausa inicial de 20 ms. Adaptalos al manual dentro de los rangos de 1 a 512 bytes y de 1 a 1000 ms. Se aplica el menor entre el límite elegido y [el que informa Core Bluetooth](https://developer.apple.com/documentation/corebluetooth/cbperipheral/maximumwritevaluelength%28for%3A%29). La pausa es un mínimo entre escrituras.
- **Con respuesta**, se espera el resultado de cada [escritura GATT](https://developer.apple.com/documentation/corebluetooth/cbperipheral/writevalue%28_%3Afor%3Atype%3A%29). La respuesta solo acredita esa escritura.
- **Sin respuesta**, se espera a que [haya espacio en el búfer](https://developer.apple.com/documentation/corebluetooth/cbperipheral/cansendwritewithoutresponse). El contador refleja lo entregado a Core Bluetooth. Antes de cerrar se deja una pausa de al menos 500 ms y se comprueba la disponibilidad del búfer. No hay garantía de recepción ni de impresión.

## Interrupciones y tiempos de espera

| Etapa | Límite de la app |
| --- | --- |
| Conexión TCP, incluido el posible permiso | 30 s |
| Inicio y permiso de Bluetooth | 60 s |
| Búsqueda BLE, conexión BLE y consulta GATT | 15 s por etapa |
| Escritura pendiente o espera de espacio | 15 s sin avance |

La hoja permanece abierta durante el envío. **Cancelar envío** detiene las siguientes escrituras y libera el transporte. Una [desconexión BLE](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/cancelperipheralconnection%28_%3A%29) puede dejar operaciones pendientes. Ante un corte, una cancelación o un vencimiento, una escritura en curso puede haber llegado aunque el contador siga en cero. **Revisá el papel y el estado del equipo antes de decidir si hace falta otro trabajo.** No hay reintentos ni reanudación de un trabajo parcial.

## Verificación sin impresora

```sh
swift test --scratch-path .build/direct-printer --filter DirectPrint
```

Las pruebas usan imágenes sintéticas, direcciones ficticias, un reloj simulado y transportes en memoria. Cubren validación, selección por anuncio, coincidencia con el raster exportado, rechazo de ESC/POS, pausas, búfer lleno, interrupciones y eventos tardíos. No activan Bluetooth ni se conectan a equipos. Quedan pendientes las pruebas físicas de compatibilidad, permisos, velocidad, márgenes y avance de papel.
