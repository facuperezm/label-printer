import Foundation

/// Pixels from the top left. Keep the two original L11 sizes decodable as integers.
public struct CanvasSize: Hashable, Codable, CaseIterable, Sendable {
    public static let standard = CanvasSize(228, 96)
    public static let short = CanvasSize(176, 96)
    public static let allCases = [standard, short]
    public static let allowed = 32...2048

    public let width: Int
    public let height: Int
    public var originX: Int { (width - 228) / 2 }
    public var originY: Int { (height - 96) / 2 }
    public var supportsL11: Bool { Self.allCases.contains(self) }
    public var pixelCount: Int { width * height }
    public var bytesPerPrinterRow: Int { (height + 7) / 8 }

    private init(_ width: Int, _ height: Int) {
        self.width = width
        self.height = height
    }

    public init?(width: Int, height: Int) {
        guard Self.allowed.contains(width), Self.allowed.contains(height) else { return nil }
        self.init(width, height)
    }

    private enum Key: CodingKey { case width, height }

    public init(from decoder: Decoder) throws {
        if let value = try? decoder.singleValueContainer().decode(Int.self) {
            guard let legacy = Self.allCases.first(where: { $0.width == value }) else { throw BitmapError.invalidImageSize }
            self = legacy
        } else {
            let fields = try decoder.container(keyedBy: Key.self)
            guard let size = try Self(width: fields.decode(Int.self, forKey: .width),
                                      height: fields.decode(Int.self, forKey: .height)) else { throw BitmapError.invalidImageSize }
            self = size
        }
    }

    public func encode(to encoder: Encoder) throws {
        if supportsL11 {
            var value = encoder.singleValueContainer()
            try value.encode(width)
        } else {
            var fields = encoder.container(keyedBy: Key.self)
            try fields.encode(width, forKey: .width)
            try fields.encode(height, forKey: .height)
        }
    }
}

public enum BitmapError: LocalizedError {
    case invalidImageSize
    case renderFailed
    case invalidAsset

    public var errorDescription: String? {
        switch self {
        case .invalidImageSize: "La imagen no coincide con el tamaño del lienzo."
        case .renderFailed: "No se pudo crear la imagen de la etiqueta."
        case .invalidAsset: "No se pudo leer la imagen. Elegí otro archivo."
        }
    }
}

/// A single threshold pass shared by preview and encoding. Each pixel is 0 or 255.
public struct MonochromeBitmap: Equatable, Sendable {
    public let size: CanvasSize
    public let pixels: [UInt8]

    public init(gray: [UInt8], size: CanvasSize = .standard, threshold: UInt8 = 130) throws {
        guard gray.count == size.pixelCount else { throw BitmapError.invalidImageSize }
        self.size = size
        var binary = gray
        binary.withUnsafeMutableBufferPointer { bytes in
            for index in bytes.indices { bytes[index] = bytes[index] < threshold ? 0 : 255 }
        }
        pixels = binary
    }

    public var isBlank: Bool { !pixels.contains(0) }

    /// One clockwise rotation, MSB first. Unused low-order bits remain white.
    func printerRaster() -> Data {
        let stride = size.bytesPerPrinterRow
        var raster = [UInt8](repeating: 0, count: stride * size.width)
        for y in 0..<size.height {
            let u = size.height - 1 - y
            let mask = UInt8(0x80 >> (u % 8))
            for x in 0..<size.width where pixels[y * size.width + x] == 0 {
                raster[x * stride + u / 8] |= mask
            }
        }
        return Data(raster)
    }
}
