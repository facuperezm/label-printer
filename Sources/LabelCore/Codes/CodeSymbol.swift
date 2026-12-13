import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// Una imagen lista para insertar y su vista previa sobre una etiqueta vacía.
public struct CodeSymbol: Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case qr = "QR"
        case code128 = "Code 128"
    }

    public let element: LabelElement
    public let bitmap: MonochromeBitmap
    public let pixelsPerModule: Int

    public var warning: String? {
        guard pixelsPerModule == 1 else { return nil }
        let wider = element.width * 2
        if CanvasSize.allowed.contains(wider) {
            return "Las barras más finas miden 1 px. Para llegar a 2 px, acortá el texto o usá un lienzo de al menos \(wider) px de ancho."
        }
        return "Las barras más finas miden 1 px. Para facilitar la lectura, acortá el texto o probá con un QR."
    }

    private static let context = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])
    private static let gray = CGColorSpaceCreateDeviceGray()

    public init(kind: Kind, text: String, size: CanvasSize) throws {
        var roll = RollProfile()
        roll.size = size
        try self.init(kind: kind, text: text, roll: roll)
    }

    public init(kind: Kind, text: String, roll: RollProfile) throws {
        let size = roll.size
        let source = try Self.modules(kind: kind, text: text)
        let margin = kind == .qr ? 4 : 10
        let modules = Int(source.extent.width) + 2 * margin

        // Si una imagen impar ocupa un eje impar completo, el editor redondea
        // el origen de ±0,5 a ±1 y recorta un píxel.
        let width = size.width / 2 * 2
        let height = size.height / 2 * 2
        let scale: Int
        let imageHeight: Int
        let paddingY: Int
        switch kind {
        case .qr:
            scale = min(width, height) / modules
            guard scale >= 2 else { throw CodeSymbolError.qrTooLarge(side: modules * 2) }
            imageHeight = modules * scale
            paddingY = margin * scale
        case .code128:
            guard modules <= CanvasSize.allowed.upperBound else { throw CodeSymbolError.tooLong(kind) }
            // En etiquetas muy bajas limitamos el ancho de barra, sin forzar
            // barras de un solo píxel cuando hay espacio para dos.
            scale = min(width / modules, max(2, height / 24))
            guard scale >= 1 else { throw CodeSymbolError.barcodeTooWide(width: modules + modules % 2) }
            imageHeight = min(height * 3 / 4, modules * scale)
            paddingY = max(1, imageHeight / 18)
        }
        let imageWidth = modules * scale
        let transform = CGAffineTransform(a: CGFloat(scale), b: 0, c: 0,
                                          d: CGFloat(imageHeight - 2 * paddingY) / source.extent.height,
                                          tx: CGFloat(margin * scale), ty: CGFloat(paddingY))
        let paper = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight))
        let image = source.samplingNearest().transformed(by: transform).composited(over: paper)
        guard let png = Self.context.pngRepresentation(of: image, format: .L8, colorSpace: Self.gray) else {
            throw CodeSymbolError.renderFailed
        }

        var element = LabelElement(.image(png), width: imageWidth, height: imageHeight)
        let anchor = element.anchor(on: roll)
        element.x += size.width / 2 - Int(anchor.x)
        element.y += size.height / 2 - Int(anchor.y)
        let document = LabelDocument(name: kind.rawValue, elements: [element])
        let preview = try LabelRenderer.render(document, roll: roll)
        guard preview.clipped.isEmpty, !preview.bitmap.isBlank else { throw CodeSymbolError.renderFailed }
        self.element = element
        bitmap = preview.bitmap
        pixelsPerModule = scale
    }

    private static func modules(kind: Kind, text: String) throws -> CIImage {
        // Acotamos lo que recibe el filtro aun en el caso más compacto.
        // QR M admite 5596 dígitos. Code 128 usa 11 módulos por par de dígitos.
        let byteLimit = kind == .qr ? 5596 : CanvasSize.allowed.upperBound / 11 * 2
        guard text.utf8.count <= byteLimit else { throw CodeSymbolError.tooLong(kind) }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CodeSymbolError.empty
        }
        switch kind {
        case .qr:
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(text.utf8)
            filter.correctionLevel = "M"
            guard let image = filter.outputImage else { throw CodeSymbolError.tooLong(kind) }

            // Los localizadores del QR permiten medir el borde que ya incluyó
            // Core Image a partir de la primera fila con tinta.
            let side = Int(image.extent.width)
            guard side > 0, image.extent.width == image.extent.height else { throw CodeSymbolError.renderFailed }
            var pixels = [UInt8](repeating: 255, count: side * side)
            context.render(image, toBitmap: &pixels, rowBytes: side, bounds: image.extent,
                           format: .L8, colorSpace: gray)
            guard let first = pixels.firstIndex(of: 0) else { throw CodeSymbolError.renderFailed }
            let border = CGFloat(first / side)
            let bounds = image.extent.insetBy(dx: border, dy: border)
            return image.cropped(to: bounds).transformed(by: .init(translationX: -bounds.minX, y: -bounds.minY))
        case .code128:
            guard text.utf8.allSatisfy({ (32...126).contains($0) }) else {
                throw CodeSymbolError.unsupportedCharacters
            }
            let filter = CIFilter.code128BarcodeGenerator()
            filter.message = Data(text.utf8)
            filter.quietSpace = 0
            filter.barcodeHeight = 1
            guard let image = filter.outputImage else { throw CodeSymbolError.tooLong(kind) }
            return image
        }
    }
}

public enum CodeSymbolError: LocalizedError, Equatable, Sendable {
    case empty
    case unsupportedCharacters
    case tooLong(CodeSymbol.Kind)
    case qrTooLarge(side: Int)
    case barcodeTooWide(width: Int)
    case renderFailed

    public var errorDescription: String? {
        switch self {
        case .empty:
            "Escribí el contenido del código."
        case .unsupportedCharacters:
            "Code 128 admite letras de la A a la Z, números y signos básicos. Para usar tildes, ñ o saltos de línea, elegí QR."
        case .tooLong(.qr):
            "El contenido supera la capacidad del QR. Acortá el texto o usá un enlace más corto."
        case .tooLong(.code128):
            "El texto es demasiado largo para Code 128 en esta etiqueta. Acortalo o elegí QR."
        case .qrTooLarge(side: 58):
            "Un QR necesita al menos 58 × 58 px. Elegí un lienzo más grande."
        case .qrTooLarge(let side):
            "Este QR necesita al menos \(side) × \(side) px. Acortá el contenido o elegí un lienzo más grande."
        case .barcodeTooWide(width: 66):
            "Code 128 necesita al menos 66 px de ancho. Elegí un lienzo más ancho."
        case .barcodeTooWide(let width):
            "Este código necesita al menos \(width) px de ancho. Acortá el texto, elegí QR o usá un lienzo más ancho."
        case .renderFailed:
            "No se pudo generar la imagen. Revisá el contenido y el tamaño de la etiqueta."
        }
    }
}
