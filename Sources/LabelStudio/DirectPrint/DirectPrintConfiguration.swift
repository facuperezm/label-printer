import LabelCore
import SwiftUI

/// Solo vive mientras está abierta la hoja. No toma datos de otros perfiles de impresión.
struct DirectPrintDraft: Equatable {
    enum Link { case tcp, ble }
    var link = Link.tcp
    var format: ThermalFormat?
    var orientation = ThermalOrientation.original
    var address = ""
    var port = "9100"
    var name = ""
    var service = ""
    var characteristic = ""
    var writeType: DirectBLEWrite?
    var chunk = "20"
    var delay = "20"

    func destination() throws -> DirectPrintDestination {
        switch link {
        case .tcp:
            return .tcp(try DirectTCPPrinter(address: address, port: port))
        case .ble:
            guard let writeType else { throw MissingWriteType() }
            guard let size = Int(chunk), String(size) == chunk else { throw DirectPrintError.chunk }
            guard let pause = Int(delay), String(pause) == delay else { throw DirectPrintError.delay }
            return .ble(try DirectBLEPrinter(name: name, service: service, characteristic: characteristic,
                                            writeType: writeType, chunkSize: size, delayMS: pause))
        }
    }

    var guidance: String? {
        guard format != nil else { return "Elegí el lenguaje que admite tu impresora según el manual." }
        if link == .tcp, address.isEmpty { return "Ingresá la IPv4 de la impresora en tu red local." }
        if link == .ble, name.isEmpty || service.isEmpty || characteristic.isEmpty {
            return "Completá el nombre anunciado y los dos UUID que indica el fabricante."
        }
        do { _ = try destination(); return nil }
        catch { return error.localizedDescription }
    }

    private struct MissingWriteType: LocalizedError {
        var errorDescription: String? { "Elegí el tipo de escritura que indica el manual." }
    }
}

extension ThermalFormat {
    var directTitle: String {
        switch self {
        case .zpl: "ZPL II · ^GF"
        case .tspl(let resolution): "TSPL/TSPL2 · \(resolution.rawValue) ppp"
        case .escPOSGraphics: "ESC/POS · GS ( L · 112 y 50"
        case .escPOS: "ESC/POS · GS v 0 · Clásico"
        }
    }

    var directHint: String {
        switch self {
        case .zpl: "Usá un rollo ya configurado. Verificá que el cabezal admita el ancho de la imagen."
        case .tspl(let resolution):
            "Requiere BITMAP binario. SIZE usa \(resolution.dotsPerMillimeter) puntos/mm. Revisá la resolución del cabezal y la separación del rollo."
        case .escPOSGraphics: "Verificá las funciones 112 y 50 en modo estándar. Empezá con una línea vacía."
        case .escPOS: "GS v 0 es un comando antiguo. Usalo solo en modelos compatibles, en modo estándar y con la línea vacía."
        }
    }
}

extension DirectBLEWrite {
    var directTitle: String { self == .withResponse ? "Con respuesta" : "Sin respuesta" }
}

struct DirectPrintConfiguration: View {
    @Binding var draft: DirectPrintDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Lenguaje de impresión").font(.headline).accessibilityAddTraits(.isHeader)
            Picker("Lenguaje de impresión", selection: $draft.format) {
                Text("Elegí el lenguaje y la variante").tag(ThermalFormat?.none)
                Divider()
                option(.zpl)
                ForEach(TSPLResolution.allCases, id: \.self) { option(.tspl(resolution: $0)) }
                Divider()
                option(.escPOSGraphics)
                option(.escPOS)
            }
            .labelsHidden().frame(maxWidth: .infinity)
            hint(draft.format?.directHint ?? "Consultá el manual de tu modelo. La app no detecta ni prueba lenguajes.")
            Divider()
            Text("Conexión").font(.headline).accessibilityAddTraits(.isHeader)
            Picker("Conexión", selection: $draft.link) {
                Text("Red local · TCP").tag(DirectPrintDraft.Link.tcp)
                Text("Bluetooth LE").tag(DirectPrintDraft.Link.ble)
            }
            .pickerStyle(.segmented).labelsHidden()
            switch draft.link {
            case .tcp:
                HStack(alignment: .top, spacing: 14) {
                    field("Dirección IPv4", $draft.address)
                    field("Puerto RAW", $draft.port).frame(width: 100)
                }
                hint("Usá la misma subred Wi-Fi o Ethernet que la impresora. El envío TCP es directo y sin cifrado.")
            case .ble:
                field("Nombre anunciado exacto", $draft.name)
                field("UUID del servicio", $draft.service)
                field("UUID de la característica de escritura", $draft.characteristic)
                Picker("Escritura GATT", selection: $draft.writeType) {
                    Text("Elegí el tipo").tag(DirectBLEWrite?.none)
                    ForEach([DirectBLEWrite.withResponse, .withoutResponse], id: \.self) { type in
                        Text(type.directTitle).tag(Optional(type))
                    }
                }
                HStack(spacing: 14) {
                    field("Máximo (bytes)", $draft.chunk)
                    field("Pausa (ms)", $draft.delay)
                }
                hint("Solo GATT transparente. Usá los límites del manual. La impresora debe anunciar su nombre y el servicio indicado.")
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func option(_ format: ThermalFormat) -> some View {
        Text(format.directTitle).tag(Optional(format))
    }

    private func field(_ title: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("", text: value)
                .font(.system(.body, design: .monospaced))
                .autocorrectionDisabled()
                .accessibilityLabel(title)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}
