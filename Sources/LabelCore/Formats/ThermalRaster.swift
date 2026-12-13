import CoreGraphics
import Foundation

/// Giro respecto del lienzo del editor. Los grados positivos son horarios.
public enum ThermalOrientation: Int, CaseIterable, Sendable {
    case original = 0
    case clockwise = 90
    case upsideDown = 180
    case counterclockwise = 270
}

/// Resolución nominal del cabezal y equivalencia métrica que usa TSC para SIZE.
public enum TSPLResolution: Int, CaseIterable, Sendable {
    case dpi203 = 203
    case dpi300 = 300
    case dpi600 = 600

    public var dotsPerMillimeter: Int {
        switch self {
        case .dpi203: 8
        case .dpi300: 12
        case .dpi600: 24
        }
    }

    // Redondear hacia arriba evita perder el último punto si el equipo trunca.
    func millimeters(_ dots: Int) -> String {
        (Double(dots) / Double(dotsPerMillimeter)).formatted(
            .number.locale(Locale(identifier: "en_US_POSIX"))
                .grouping(.never).precision(.fractionLength(0...3)).rounded(rule: .up)
        )
    }
}

public enum ThermalFormat: Hashable, Sendable {
    case zpl
    case tspl(resolution: TSPLResolution)
    /// ESC/POS clásico, GS v 0.
    case escPOS
    /// ESC/POS gráfico, GS ( L con las funciones 112 y 50.
    case escPOSGraphics

    public var fileExtension: String {
        switch self {
        case .zpl: "zpl"
        case .tspl: "tspl"
        case .escPOS, .escPOSGraphics: "escpos"
        }
    }
}

public enum ThermalFormatError: LocalizedError {
    case rasterTooLarge
    case realTimeCommandInRaster

    public var errorDescription: String? {
        switch self {
        case .rasterTooLarge:
            "La imagen supera el tamaño que admite el formato elegido."
        case .realTimeCommandInRaster:
            "Algunos equipos ESC/POS podrían interpretar parte de la imagen como una orden en tiempo real. Probá otro giro o elegí otro formato compatible."
        }
    }
}

/// Una etiqueta a escala 1:1. La vista previa y los archivos comparten las mismas filas.
public struct ThermalRaster: Sendable {
    /// Ancho y alto útiles en puntos, después del giro y sin relleno.
    public let width: Int
    public let height: Int
    public let bytesPerRow: Int
    private let bytes: [UInt8]

    public init(bitmap: MonochromeBitmap, orientation: ThermalOrientation = .original) {
        let w = bitmap.size.width, h = bitmap.size.height
        switch orientation {
        case .original, .upsideDown: (width, height) = (w, h)
        case .clockwise, .counterclockwise: (width, height) = (h, w)
        }
        bytesPerRow = (width + 7) / 8
        // Un bit por punto, negro = 1. Los bits bajos sobrantes quedan en blanco.
        var packed = [UInt8](repeating: 0, count: bytesPerRow * height)
        for y in 0..<h {
            for x in 0..<w where bitmap.pixels[y * w + x] == 0 {
                let (column, row) = switch orientation {
                case .original: (x, y)
                case .clockwise: (h - 1 - y, x)
                case .upsideDown: (w - 1 - x, h - 1 - y)
                case .counterclockwise: (y, w - 1 - x)
                }
                packed[row * bytesPerRow + column / 8] |= 0x80 >> (column % 8)
            }
        }
        bytes = packed
    }

    /// Core Graphics y BITMAP de TSC representan el blanco con unos.
    private var whiteIsOne: Data { Data(bytes.map { ~$0 }) }

    public func image() throws -> CGImage {
        guard let provider = CGDataProvider(data: whiteIsOne as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 1, bitsPerPixel: 1,
                                  bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: [], provider: provider, decode: nil,
                                  shouldInterpolate: false, intent: .defaultIntent)
        else { throw BitmapError.renderFailed }
        return image
    }

    /// Genera un archivo de una sola etiqueta en memoria. No escribe ni envía datos.
    public func data(for format: ThermalFormat) throws -> Data {
        switch format {
        case .zpl:
            // ^GFA cuenta bytes sin codificar en ambos campos. El rollo ya debe estar configurado.
            var output = Array("^XA".utf8)
            output.reserveCapacity(bytes.count * 2 + 64)
            let hex = Array("0123456789ABCDEF".utf8)
            for (row, band) in try bands(maxBytes: 99_999) {
                output.append(contentsOf: "^FO0,\(row)^GFA,\(band.count),\(band.count),\(bytesPerRow),".utf8)
                for byte in band {
                    output.append(hex[Int(byte >> 4)])
                    output.append(hex[Int(byte & 0x0F)])
                }
                output.append(contentsOf: "^FS".utf8)
            }
            output.append(contentsOf: "^XZ".utf8)
            return Data(output)

        case .tspl(let resolution):
            let size = "SIZE \(resolution.millimeters(width)) mm,\(resolution.millimeters(height)) mm"
            var output = Data("\(size)\r\nCLS\r\nBITMAP 0,0,\(bytesPerRow),\(height),0,".utf8)
            output.append(whiteIsOne)
            output.append(contentsOf: "\r\nPRINT 1,1\r\n".utf8)
            return output

        case .escPOS:
            var output = Data([0x1D, 0x76, 0x30, 0x00])
            try output.appendWord(bytesPerRow)
            try output.appendWord(height)
            output.append(contentsOf: bytes)
            return try output.checkingRealTimeCommands()

        case .escPOSGraphics:
            var output = Data(capacity: bytes.count + 22)
            // La función 112 lleva diez bytes de parámetros y expresa ambos ejes en puntos.
            for (_, band) in try bands(maxBytes: Int(UInt16.max) - 10) {
                output.append(contentsOf: [0x1D, 0x28, 0x4C])
                try output.appendWord(10 + band.count)
                output.append(contentsOf: [0x30, 0x70, 0x30, 1, 1, 0x31])
                try output.appendWord(width)
                try output.appendWord(band.count / bytesPerRow)
                output.append(contentsOf: band)
                output.append(contentsOf: [0x1D, 0x28, 0x4C, 2, 0, 0x30, 0x32])
            }
            return try output.checkingRealTimeCommands()
        }
    }

    /// Cada franja comparte el almacenamiento del raster y contiene filas enteras.
    private func bands(maxBytes: Int) throws -> [(row: Int, pixels: ArraySlice<UInt8>)] {
        let rows = maxBytes / bytesPerRow
        guard rows > 0 else { throw ThermalFormatError.rasterTooLarge }
        return stride(from: 0, to: height, by: rows).map { start in
            let end = min(start + rows, height)
            return (start, bytes[(start * bytesPerRow)..<(end * bytesPerRow)])
        }
    }
}

private extension Data {
    mutating func appendWord(_ value: Int) throws {
        guard let word = UInt16(exactly: value) else { throw ThermalFormatError.rasterTooLarge }
        append(UInt8(word & 0xFF))
        append(UInt8(word >> 8))
    }

    // Epson puede reconocer órdenes DLE incluso dentro de una imagen. Revisar el
    // archivo completo evita cambiar el estado del equipo con GS ( D.
    func checkingRealTimeCommands() throws -> Data {
        for i in indices.dropLast(2) where self[i] == 0x10 {
            let parameters = self[(i + 3)...]
            let first = parameters.first ?? 0xFF
            let second = parameters.dropFirst().first ?? 0xFF
            let matches = switch (self[i + 1], self[i + 2]) {
            case (0x04, 1...4), (0x05, 0...2): true
            case (0x04, 7), (0x04, 18): first == 1 || first == 2
            case (0x04, 8): first == 3
            case (0x14, 1): first <= 1 && (1...8).contains(second)
            case (0x14, 2): first == 1 && second == 8
            case (0x14, 3): parameters.count >= 5 // Los parámetros dependen del modelo.
            case (0x14, 7): [1, 2, 4, 5].contains(first)
            case (0x14, 8): parameters.starts(with: [1, 3, 20, 1, 6, 2, 8])
            default: false
            }
            if matches { throw ThermalFormatError.realTimeCommandInRaster }
        }
        return self
    }
}
