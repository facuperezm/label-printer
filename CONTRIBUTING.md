# Cómo contribuir a Label Studio

Las contribuciones de mayor utilidad son pruebas por modelo, mejoras de accesibilidad, perfiles de papel, documentación e implementaciones verificables de protocolos. Se aceptan informes en español o en inglés.

## Probar una impresora

1. Buscá el modelo y su variante en la [matriz de compatibilidad](docs/COMPATIBILITY.md).
2. Comprobá qué ruta y qué lenguaje admite esa variante en el manual del fabricante. Incluí el enlace a la página o sección precisa.
3. Empezá con una plantilla ficticia de una sola etiqueta. Si hace falta imprimir, elegí una sola copia. Si la operación queda sin confirmar, revisá la cola y el papel antes de repetirla.
4. Describí por separado lo que aceptó el sistema, lo que confirmó el dispositivo y lo que salió en papel. En la foto deben verse solo datos de ejemplo y el área necesaria para evaluar márgenes, escala y orientación.

**Todo informe público se puede descargar.** Omití el nombre Bluetooth completo, UUID del dispositivo, números de serie, direcciones MAC o IP, redes, nombres de usuario y rutas personales. Usá nombres de modelo como «P11». Los UUID del servicio y las características que figuran en un manual público son útiles.

## Preparar cambios

Usá macOS 14 o posterior, Swift 6 y las herramientas de desarrollo de Apple. Para revisar el resultado antes de abrir una propuesta de cambio, ejecutá

```sh
swift test -c release
./scripts/build-app.sh debug --output-dir .build/development
git diff --check
git diff --cached --stat
```

- Conservá el documento editable separado de su mapa de bits. Las guías, las miniaturas y el zoom de la interfaz quedan fuera del trabajo.
- Si agregás una salida, mantené el codificador independiente del canal físico. Adjuntá una prueba de reconstrucción por píxel, dimensiones límite y orden de bytes. Incluí el comportamiento ante cancelación, desconexión y confirmación tardía.
- Usá dobles de prueba. Los tests y la compilación deben funcionar sin abrir puertos, buscar equipos cercanos, pedir permisos ni consumir papel.
- Para un cambio visual, probá tema claro y oscuro, teclado, VoiceOver y el tamaño mínimo de la ventana. Si incluís una captura, usá una biblioteca vacía con los diseños de ejemplo.
- Eliminá de las propuestas de cambio datos reales, trazas de impresión, exportaciones de trabajo y secretos de firma. Revisá también el correo de autor de tus commits y los metadatos de archivos adjuntos. GitHub [permite ocultar tu correo de autor](https://docs.github.com/en/account-and-profile/how-tos/email-preferences/setting-your-commit-email-address).

## Archivos y datos privados

La biblioteca y el historial están en la carpeta local de Application Support, fuera del proyecto. No adjuntes esos archivos ni una copia de esa carpeta. La biblioteca puede contener etiquetas completas, imágenes y perfiles. El historial puede incluir miniaturas, respuestas BLE y nombres de impresoras. Un diseño editable conserva incluso las capas ocultas.

Los archivos térmicos y los códigos QR pueden contener información legible. Creá un caso nuevo con valores ficticios para reproducir problemas. Los únicos archivos de ejemplo incluidos intencionalmente están en [designs](designs). Evitá publicar credenciales de desarrollador, certificados, perfiles de aprovisionamiento o datos del llavero.

## Distribución

Este proyecto se distribuye bajo la [licencia MIT](LICENSE). Usá únicamente recursos originales, aportados con permiso o compatibles con la distribución del proyecto. Para una biblioteca nueva, documentá licencia, soporte de Intel y Apple Silicon y comportamiento sin conexión. La [guía de distribución](docs/RELEASE.md) describe el empaquetado y sus controles.

## Reporting printer support in English

Please include the exact model and variant, macOS and app versions, paper dimensions, connection type, printer language, a public manual link and the observed result. Separate submission, acknowledgement and physical output. Test with fictional content. Omit Bluetooth names, device identifiers, serial numbers, network addresses, personal paths, raw logs and library files.
