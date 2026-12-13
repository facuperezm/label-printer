import CoreGraphics
import Foundation

public struct VariablePDFSize: Equatable, Sendable {
    public static let defaultDensity = 8.0
    public static let densityRange = 1.0...64.0
    public let widthMM: Double
    public let heightMM: Double

    public init(canvas: CanvasSize, dotsPerMillimeter: Double = Self.defaultDensity) throws {
        guard Self.densityRange.contains(dotsPerMillimeter) else { throw VariablePDFError.invalidDensity }
        widthMM = Double(canvas.width) / dotsPerMillimeter
        heightMM = Double(canvas.height) / dotsPerMillimeter
    }

    /// The PDF coordinate system uses 72 points per inch, independent of raster density.
    public var mediaBox: CGRect {
        CGRect(x: 0, y: 0, width: widthMM * 72 / 25.4, height: heightMM * 72 / 25.4)
    }
}

public enum VariablePDFError: LocalizedError, Equatable {
    case invalidDensity, invalidDestination, writeFailed

    public var errorDescription: String? {
        switch self {
        case .invalidDensity: "Ingresá una densidad de 1 a 64 puntos por milímetro."
        case .invalidDestination: "Elegí dónde guardar el archivo PDF en tu Mac."
        case .writeFailed: "No se pudo completar el PDF. Revisá el espacio disponible y volvé a intentarlo."
        }
    }
}

extension VariableBatch {
    /// Writes directly to a file on the destination volume. Never publish an incomplete batch.
    public func exportPDF(to url: URL, dotsPerMillimeter: Double = VariablePDFSize.defaultDensity,
                          progress: (Int) -> Void = { _ in }) throws {
        let size = try VariablePDFSize(canvas: roll.size, dotsPerMillimeter: dotsPerMillimeter)
        guard url.isFileURL, !url.hasDirectoryPath else { throw VariablePDFError.invalidDestination }
        try Task.checkCancellation()
        let files = FileManager.default
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                   appropriateFor: url, create: true)
        defer { try? files.removeItem(at: folder) }
        let temporary = folder.appendingPathComponent("Etiquetas.pdf")
        try writePages(to: temporary, size: size, progress: progress)
        try autoreleasepool {
            guard let document = CGPDFDocument(temporary as CFURL),
                  document.numberOfPages == data.rowCount,
                  document.page(at: data.rowCount) != nil else { throw VariablePDFError.writeFailed }
        }
        try Task.checkCancellation()
        if files.fileExists(atPath: url.path) {
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw VariablePDFError.invalidDestination
            }
            _ = try files.replaceItemAt(url, withItemAt: temporary)
        } else {
            try files.moveItem(at: temporary, to: url)
        }
    }

    private func writePages(to url: URL, size: VariablePDFSize, progress: (Int) -> Void) throws {
        var box = size.mediaBox
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { throw VariablePDFError.writeFailed }
        defer { context.closePDF() }
        try forEachPreview(progress: progress) { _, preview in
            let image = try preview.label.bitmap.image()
            context.beginPDFPage(nil)
            context.interpolationQuality = .none
            context.setShouldAntialias(false)
            context.draw(image, in: box)
            context.endPDFPage()
        }
    }
}
