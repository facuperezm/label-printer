import CoreGraphics
import Foundation

/// Cada destino se valida sin abrir conexiones, resolver nombres ni crear un gestor Bluetooth.
public enum DirectPrintDestination: Equatable, Sendable {
    case tcp(DirectTCPPrinter)
    case ble(DirectBLEPrinter)
}

public enum DirectPrintError: LocalizedError, Equatable {
    case blank, address, port, name, service, characteristic, chunk, delay

    public var errorDescription: String? {
        switch self {
        case .blank: "Agregá contenido visible a la etiqueta."
        case .address: "Ingresá una IPv4 privada o de enlace local, sin el puerto."
        case .port: "Ingresá el puerto RAW del fabricante, de 1 a 65535."
        case .name: "Copiá el nombre Bluetooth exacto, sin espacios al principio ni al final."
        case .service: "Revisá el UUID del servicio BLE. Usá 4 u 8 dígitos hexadecimales o un UUID de 128 bits con guiones."
        case .characteristic: "Revisá el UUID de escritura. Usá 4 u 8 dígitos hexadecimales o un UUID de 128 bits con guiones."
        case .chunk: "Elegí un máximo de 1 a 512 bytes por escritura."
        case .delay: "Elegí una pausa de 1 a 1000 ms entre escrituras."
        }
    }
}

public struct DirectTCPPrinter: Equatable, Sendable {
    public let address: String
    public let port: UInt16
    let ip: UInt32

    public init(address: String, port: String = "9100") throws {
        // Sin formas abreviadas, notación octal, nombres de host, URL ni zonas de interfaz.
        guard (7...15).contains(address.utf8.count) else { throw DirectPrintError.address }
        let parts = address.split(separator: ".", omittingEmptySubsequences: false)
        let bytes = parts.compactMap { UInt8($0) }
        guard bytes.count == 4, bytes.map(String.init).joined(separator: ".") == address,
              bytes[0] == 10 ||
              (bytes[0] == 172 && (16...31).contains(bytes[1])) ||
              (bytes[0] == 192 && bytes[1] == 168) ||
              (bytes[0] == 169 && bytes[1] == 254 && (1...254).contains(bytes[2]))
        else { throw DirectPrintError.address }
        guard (1...5).contains(port.utf8.count), let number = UInt16(port), number > 0, String(number) == port
        else { throw DirectPrintError.port }
        self.address = address
        self.port = number
        ip = bytes.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

public enum DirectBLEWrite: Hashable, Sendable {
    case withResponse, withoutResponse
}

public struct DirectBLEPrinter: Equatable, Sendable {
    public let name: String
    public let service: String
    public let characteristic: String
    public let writeType: DirectBLEWrite
    public let chunkSize: Int
    public let delayMS: Int

    public init(name: String, service: String, characteristic: String, writeType: DirectBLEWrite,
                chunkSize: Int = 20, delayMS: Int = 20) throws {
        guard (1...248).contains(name.utf8.count), name == name.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { throw DirectPrintError.name }
        guard Self.validUUID(service) else { throw DirectPrintError.service }
        guard Self.validUUID(characteristic) else { throw DirectPrintError.characteristic }
        guard (1...512).contains(chunkSize) else { throw DirectPrintError.chunk }
        guard (1...1000).contains(delayMS) else { throw DirectPrintError.delay }
        self.name = name
        self.service = service.uppercased()
        self.characteristic = characteristic.uppercased()
        self.writeType = writeType
        self.chunkSize = chunkSize
        self.delayMS = delayMS
    }

    // No usar el nombre recordado por macOS, coincidencias parciales ni equivalencia Unicode.
    func matches(advertisedName: String?) -> Bool {
        advertisedName?.utf8.elementsEqual(name.utf8) == true
    }

    private static func validUUID(_ value: String) -> Bool {
        switch value.utf8.count {
        case 4, 8:
            return value.allSatisfy { $0.isASCII && $0.isHexDigit } && value.contains { $0 != "0" }
        case 36:
            guard let uuid = UUID(uuidString: value), uuid.uuidString == value.uppercased() else { return false }
            return value.contains { $0 != "0" && $0 != "-" }
        default:
            return false
        }
    }
}

/// Guarda exactamente el raster que se muestra durante la revisión.
public struct DirectPrintLabel: Sendable {
    public let orientation: ThermalOrientation
    public let image: CGImage
    let raster: ThermalRaster

    public init(bitmap: MonochromeBitmap, orientation: ThermalOrientation = .original) throws {
        guard !bitmap.isBlank else { throw DirectPrintError.blank }
        self.orientation = orientation
        raster = ThermalRaster(bitmap: bitmap, orientation: orientation)
        image = try raster.image()
    }
}

/// Una copia inmutable. El nombre del documento nunca se interpola en el lenguaje de impresión.
public struct DirectPrintJob: Sendable {
    public let label: DirectPrintLabel
    public let format: ThermalFormat
    public let destination: DirectPrintDestination
    public var byteCount: Int { bytes.count }
    let bytes: Data

    public init(label: DirectPrintLabel, format: ThermalFormat, destination: DirectPrintDestination) throws {
        self.label = label
        self.format = format
        self.destination = destination
        bytes = try label.raster.data(for: format)
    }
}
