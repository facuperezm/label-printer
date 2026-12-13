# Compilar y distribuir Label Studio

Necesitás una Mac con macOS 14 o posterior y Swift 6. Usá Xcode o las Command Line Tools de Apple con un SDK que permita compilar para macOS 14. Podés verificar la selección con `xcode-select -p`, `swift --version` y `xcrun --show-sdk-version`. Ejecutá los ejemplos desde la raíz del repositorio.

Para compilar en modo `release` recomendamos Swift 6.4. GitHub Actions usa Xcode 27 porque en Xcode 26.6 observamos un fallo interno de Swift 6.3.3 al optimizar la app. El paquete mantiene macOS 14 como versión mínima de ejecución.

## Crear el ZIP local

```sh
./scripts/package-release.sh
```

El comando genera una app [universal](https://developer.apple.com/documentation/apple-silicon/building-a-universal-macos-binary) para Apple Silicon e Intel. Sin `SIGN_IDENTITY`, la firma es ad hoc y no hace falta una cuenta de Apple. En `dist/` quedan dos archivos, por ejemplo `LabelStudio-1.1.0-macOS-universal-adhoc.zip` y su comprobante `.zip.sha256`. El script no abre la app ni reemplaza `dist/Label Studio.app`.

La versión 1.1.0 ofrece el ZIP de prueba con firma ad hoc. Gatekeeper puede bloquear una app descargada que no esté notarizada. Para uso personal podés compilarla en tu propia Mac. La sección de Developer ID explica cómo preparar una versión notarizada.

## Desarrollo y pruebas

```sh
./scripts/build-app.sh release
./scripts/build-app.sh debug --output-dir .build/prueba
./scripts/build-app.sh release --arch universal --output-dir .build/universal
```

`build-app.sh` genera `dist/Label Studio.app` para la arquitectura local por defecto. Si la app anterior está abierta, cerrala o indicá otro destino. El script reutiliza `.build/AppIcon.icns` y llama a `scripts/build-icon.sh` cuando falta o hay cambios en cualquiera de los dos SVG o en el generador.

| Opción | Comportamiento |
| --- | --- |
| `--arch native`, `arm64`, `x86_64` o `universal` | `build-app.sh` usa `native` y `package-release.sh` usa `universal`. En `check-release.sh` exige las arquitecturas indicadas. |
| `--output-dir DIR` | Cambia la carpeta de salida de la app o del ZIP. Las rutas relativas se toman desde donde ejecutás el comando. |
| `--scratch-path DIR` | Cambia la carpeta de SwiftPM. Los valores predeterminados son `.build/build-app` y `.build/package-release`. Cada arquitectura tiene una subcarpeta. |
| `SIGN_IDENTITY` | Variable de entorno con el nombre o la huella de la identidad de firma del llavero. Con `-` o sin valor, usa firma ad hoc. |
| `SOURCE_DATE_EPOCH` | Variable opcional que fija las fechas del ZIP ad hoc en segundos Unix. GitHub Actions usa la fecha del commit. |
| `--notarize PERFIL` | Sólo para `package-release.sh`. Envía el ZIP de la app firmada a Apple y espera el resultado. |
| `--notarized` | Sólo para `check-release.sh`. Exige Developer ID, el ticket adjunto y la evaluación de distribución de macOS. |

Para ensayar la entrega en una carpeta separada, usá las pruebas con sesiones simuladas y archivos temporales. No hace falta encender una impresora ni abrir Label Studio.

```sh
unset LABEL_FIXTURES
swift test --configuration release --scratch-path .build/release-check/tests --disable-netrc --disable-keychain
SIGN_IDENTITY=- ./scripts/package-release.sh \
  --scratch-path .build/release-check/swiftpm --output-dir .build/release-check/salida
```

## Verificar una descarga

Guardá el ZIP y su `.sha256` juntos, con los nombres originales. Desde la carpeta de descarga podés ejecutar `shasum -a 256 -c Nombre.zip.sha256` con el nombre real del comprobante de una fuente confiable. El hash permite detectar cambios en el archivo. Para comprobar quién firmó la app también necesitás verificar la firma.

Desde el repositorio podés revisar un paquete local sin ejecutarlo.

```sh
version="$(plutil -extract CFBundleShortVersionString raw App/Info.plist)"
./scripts/check-release.sh --arch universal "dist/LabelStudio-$version-macOS-universal-adhoc.zip"
./scripts/check-release.sh "dist/Label Studio.app"
```

El segundo comando requiere una app creada con `build-app.sh release`. El verificador admite la app o el ZIP. Para el ZIP comprueba primero la suma, controla las entradas antes de extraerlas y vuelve a revisar la app en una carpeta temporal. Comprueba la firma, la configuración de compilación, las arquitecturas, el destino mínimo, el ícono y los metadatos. Rechaza archivos adicionales, enlaces, símbolos de depuración e indicios de rutas personales, identificadores de equipos y credenciales comunes.

El paquete se arma desde cero con el ejecutable optimizado, `Info.plist`, el ícono y una copia de la [licencia MIT](../LICENSE) en `Contents/Resources/LICENSE.txt`. La firma y el ticket se agregan en sus pasos correspondientes. Las pruebas, los registros, la biblioteca, el historial y los símbolos de depuración quedan afuera. Esta revisión automática tiene límites. Revisá también el código, los ejemplos, los recursos y el historial que vayas a publicar.

## Firmar y notarizar para distribución directa

Necesitás una identidad **Developer ID Application** con su clave privada en el llavero y las herramientas `notarytool` y `stapler`. La firma con sello de tiempo y la notarización requieren conexión con Apple. Consultá los [requisitos de Apple](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) y su [guía de firma](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac/).

1. Verificá la identidad con `security find-identity -v -p codesigning`. Usá una identidad de aplicación para distribución directa. El certificado identifica públicamente a quien firma. Revisá el identificador del paquete, los permisos, las versiones y `LICENSE`.
2. Creá una vez el perfil en el llavero con `xcrun notarytool store-credentials label-studio-notary`. Seguí las indicaciones interactivas de Apple. Guardá las credenciales fuera del repositorio, los argumentos del script y los registros de CI.
3. Ingresá la huella de la identidad cuando se pida. El siguiente ejemplo limita la variable al comando de empaquetado.

```sh
printf 'Huella de Developer ID Application: '
read -r identity
SIGN_IDENTITY="$identity" ./scripts/package-release.sh --notarize label-studio-notary
```

Si omitís `--notarize`, la app firmada con Developer ID lleva el sufijo `-developer-id` y todavía necesita notarización para su distribución. Con la opción activa, el script verifica la app antes del envío, espera el estado `Accepted` de Apple, adjunta el ticket a la app y vuelve a crear el ZIP con `ditto`. Calcula el SHA-256 sobre el **ZIP final** y valida el ticket y Gatekeeper después de extraerlo. Si un paso falla, no entrega un paquete nuevo.

```sh
version="$(plutil -extract CFBundleShortVersionString raw App/Info.plist)"
./scripts/check-release.sh --arch universal --notarized "dist/LabelStudio-$version-macOS-universal-notarized.zip"
```

Si hay problemas, consultá `xcrun notarytool history --keychain-profile label-studio-notary` y `xcrun notarytool log ID_DE_SOLICITUD --keychain-profile label-studio-notary`. Revisá las advertencias antes de distribuir. Apple documenta el [flujo de notarización](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow), el [empaquetado con ditto](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) y el [diagnóstico de Gatekeeper](https://developer.apple.com/forums/thread/706442).

## Preparar una versión con GitHub Actions

1. Revisá la [licencia del proyecto](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/licensing-a-repository) y los derechos sobre íconos, ejemplos y recursos. Verificá los archivos que incluye Git y el historial. Agregar una exclusión a `.gitignore` no quita datos ya versionados.
2. Actualizá `CFBundleShortVersionString` y `CFBundleVersion` en `App/Info.plist`. Anotá el commit, la versión de Swift, el SDK y la arquitectura para repetir el proceso. Las marcas de tiempo, la versión de las herramientas y la firma pueden cambiar los bytes del ZIP entre compilaciones.
3. Para probar el [flujo de compilación](../.github/workflows/release.yml), abrí **Actions → Label Studio para macOS → Run workflow**, elegí `main` y confirmá con **Run workflow**. También se ejecuta al subir una etiqueta de versión como `v1.1.0` y comprueba que coincida con `CFBundleShortVersionString`. Con permisos de solo lectura, verifica la presencia de la licencia, ejecuta las pruebas y genera el paquete universal con firma ad hoc.
4. En **Artifacts** de la ejecución podés [descargar el ZIP y el SHA-256](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts) con una cuenta que tenga acceso de lectura. El flujo no publica una versión en GitHub Releases.
5. Compilá desde el mismo commit revisado. En un [borrador de GitHub Releases](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository) adjuntá el ZIP y su `.sha256`. Indicá los requisitos, la firma y los límites de compatibilidad. Para una descarga con Developer ID, notarizá localmente y comprobá el ticket. Si distribuís un paquete ad hoc de prueba, advertí junto al enlace que macOS puede bloquear la apertura. GitHub ofrece el código fuente de la etiqueta por separado.
6. Descargá el ZIP publicado, compará su SHA-256 y repetí la verificación del paquete. Diferenciá la presencia de ambas arquitecturas en el ejecutable de haber probado la interfaz en dos Mac físicas.
