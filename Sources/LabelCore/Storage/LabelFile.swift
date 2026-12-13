import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The portable format deliberately excludes printer settings, BLE identifiers, history and file paths.
public struct LabelFile: Encodable, Equatable, Sendable {
    public static let fileExtension = "labelstudio"
    public static let maxFileSize = 24 * 1_024 * 1_024
    public let version = 1
    public let canvas: CanvasSize
    public let document: LabelDocument

    public init(document: LabelDocument, canvas: CanvasSize) throws {
        var check = StudioLibrary()
        check.save(document)
        guard check.isValid, document.elements.count <= 256, document.name.utf8.count <= 1024 else {
            throw LabelFileError.unsupported
        }
        var pixelBudget = 16_777_216
        var clean = document
        for i in clean.elements.indices {
            switch clean.elements[i].content {
            case .line: continue
            case .text(let text):
                guard text.value.utf8.count <= 16_384 else { throw LabelFileError.tooLarge }
            case .image(let data):
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      CGImageSourceGetType(source) as String? == UTType.png.identifier,
                      CGImageSourceGetCount(source) == 1,
                      let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      let w = info[kCGImagePropertyPixelWidth] as? Int,
                      let h = info[kCGImagePropertyPixelHeight] as? Int,
                      (1...4096).contains(w), (1...4096).contains(h), w * h <= pixelBudget,
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
                else { throw LabelFileError.invalidImage }
                pixelBudget -= w * h
                // Re-encode pixels without copying source file properties or locations.
                clean.elements[i].content = .image(try LabelRenderer.png(image))
            }
        }
        self.document = clean
        self.canvas = canvas
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= Self.maxFileSize else { throw LabelFileError.tooLarge }
        return data
    }

    public static func read(from url: URL) throws -> LabelFile {
        guard url.isFileURL else { throw LabelFileError.unsupported }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { throw LabelFileError.unsupported }
        guard let size = values.fileSize, size <= maxFileSize else { throw LabelFileError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try decode(handle.read(upToCount: maxFileSize + 1) ?? Data())
    }

    public static func decode(_ data: Data) throws -> LabelFile {
        guard data.count <= maxFileSize else { throw LabelFileError.tooLarge }
        struct Payload: Decodable {
            let version: Int
            let canvas: CanvasSize
            let document: LabelDocument
        }
        guard let file = try? JSONDecoder().decode(Payload.self, from: data), file.version == 1 else {
            throw LabelFileError.unsupported
        }
        return try LabelFile(document: file.document, canvas: file.canvas)
    }
}

public enum LabelFileError: LocalizedError {
    case tooLarge, unsupported, invalidImage

    public var errorDescription: String? {
        switch self {
        case .tooLarge: "El diseño supera el límite de 24 MB o contiene un texto demasiado largo."
        case .unsupported: "El archivo no es un diseño válido de esta versión de Label Studio."
        case .invalidImage: "Revisá las imágenes del diseño. Deben ser PNG válidos de hasta 4096 px por lado."
        }
    }
}
