<img src="../assets/brand/AppIcon.png" width="88" height="88" alt="Label Studio icon">

# Label Studio for Mac

[Spanish guide](../README.md) · [Download the latest version for macOS](../../../releases/latest) · [Printer compatibility](COMPATIBILITY.md) · [MIT license](../LICENSE)

A native, offline editor for monochrome labels. It runs on macOS 14 and later on Apple Silicon or Intel. The interface is in Spanish. This guide includes the menu names to look for.

**Installation.** Download the universal ZIP from Releases, extract it and move Label Studio to Applications. The automated build uses a local (ad hoc) signature. It has no Developer ID signature or Apple notarization. macOS may block a downloaded copy. You can build it on your own Mac using Xcode or the Apple Command Line Tools with Swift 6.

```sh
./scripts/build-app.sh
open "dist/Label Studio.app"
```

<img src="previews/editor.png" width="900" alt="The macOS editor with the sidebar hidden and the title layer selected">

## Make a label

1. Pick a template in **Plantillas** or choose **Nuevo diseño** (⌘N). The first edit creates a local copy in **Mis diseños**. Changes are saved automatically.
2. Click a layer on the canvas or in **Capas**. Drag it, resize using the handles or enter pixel coordinates in the inspector. Hold Option while dragging to bypass snapping. You can hide layers, lock them, change stacking order and undo edits.
3. Use the toolbar to insert text, lines, images, QR codes or Code 128 barcodes. Codes are inserted as images. Preserve their original size and clear margins, then verify the printed code with a reader.
4. Choose **Impresoras y papel** (⌘,) to configure the destination and stock. The central image shows the actual monochrome output. The guides and grid are editor overlays.
5. For a paper-free test, open **Exportar → PDF a tamaño real…** and select **Exportar PDF…**. For an editable copy use ⇧⌘S. Open a shared file with ⌘O or drag it onto the canvas. [Try Órbita](../designs/Orbita.labelstudio).

**Variable data.** Open the **Inventario** template, press ⇧⌘B and choose [Inventario.csv](../designs/Inventario.csv). Map the four text layers to the four matching columns. Review warnings before exporting a one-label-per-page PDF. For automatic numbering choose **Numeración** and use two minimum digits on the first text layer. This flow never sends a print job. [CSV and batch guide](DATA.md).

## Choose a printer

| Destination | Instructions |
| --- | --- |
| macOS print queue | Use **Impresoras del Mac** and ⌘P. Select the printer and paper in the macOS panel, with one page per sheet at 100%. USB, network, AirPrint and Bluetooth support depend on the queues and drivers available to [macOS](https://support.apple.com/guide/mac-help/add-a-printer-mh14004/mac). |
| P11 using L11 over Bluetooth LE | Choose **Conectar Bluetooth**, select your device in **Cercanas**, test it with **Probar conexión**, then select **Usar impresora**. The test checks subscriptions without printing. Start with one 228 × 96 label on die-cut stock. One P11 returned `AA` on separate single-label jobs. [Verification record](P11.md). |
| Thermal printer with a documented interpreter | Export [ZPL II, TSPL or ESC/POS](FORMATS.md). For documented raw interfaces, the destination menu also offers **Impresión térmica directa…** for a single copy over local TCP or transparent BLE. [Direct printing](DIRECT.md) is experimental and tested with simulated transports. |

**Check the paper before retrying an uncertain job.** A print queue submission or a transport write cannot confirm physical output. The app never automatically resends an ambiguous job. Multiple L11 copies require individual acknowledgements.

## Privacy and development

There is no account, analytics service or cloud backend. Local designs, imported images, printer profiles and L11 history are stored in `~/Library/Application Support/Label Studio/`. **Historial** allows you to disable future thumbnails and clear past entries. Editable files include hidden layers. Export PNG or PDF to share only visible artwork. Direct TCP printing is unencrypted. Use a trusted network.

Run `swift test -c release` to test the project offline and `./scripts/package-release.sh` to create a universal ZIP. The tests use simulated devices. See the [release guide](RELEASE.md), [contributing guidelines](../CONTRIBUTING.md) and [roadmap](ROADMAP.md).
