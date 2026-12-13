import CoreGraphics
import Foundation
import LabelCore

enum SystemPrintError: LocalizedError {
    case blank, invalidSize, invalidMargins, invalidPaper, invalidScale, busy, pdf, save
    case doesNotFit(CGSize)

    var errorDescription: String? {
        switch self {
        case .blank: return "Agregá contenido visible a la etiqueta."
        case .invalidSize: return "Ingresá medidas entre 1 y 500 mm para el ancho y el alto."
        case .invalidMargins: return "Ingresá márgenes de 0 a 500 mm."
        case .invalidPaper: return "No se pudo determinar el área imprimible. Elegí otro papel en el panel de impresión."
        case .invalidScale: return "Elegí una escala del 100 % y una página por hoja para mantener el tamaño de la etiqueta."
        case .busy: return "Esperá a que termine la otra operación de impresión."
        case .pdf: return "No se pudo generar el PDF de la etiqueta."
        case .save: return "No se pudo guardar el PDF. Elegí otra carpeta o revisá los permisos de escritura."
        case .doesNotFit(let size):
            let width = SystemPrintDraft.format(size.width / SystemPrintSettings.pointsPerMM)
            let height = SystemPrintDraft.format(size.height / SystemPrintSettings.pointsPerMM)
            return "La etiqueta no entra en el área imprimible de \(width) × \(height) mm. Revisá los márgenes o elegí otro papel."
        }
    }
}

/// Una misma representación sin rotar, a escala física, para el PDF y la vista de impresión.
struct SystemPrintLabel {
    private let bitmap: MonochromeBitmap
    let settings: SystemPrintSettings
    var bounds: CGRect { CGRect(origin: .zero, size: settings.sizeInPoints) }
    private var pixelSize: CGSize {
        CGSize(width: bounds.width / CGFloat(bitmap.size.width), height: bounds.height / CGFloat(bitmap.size.height))
    }

    init(bitmap: MonochromeBitmap, settings: SystemPrintSettings) throws {
        guard settings.validSize(for: bitmap.size) else { throw SystemPrintError.invalidSize }
        guard !bitmap.isBlank else { throw SystemPrintError.blank }
        self.bitmap = bitmap
        self.settings = settings
    }

    /// Quartz puede suavizar una imagen incrustada al ampliar un PDF. Las franjas vectoriales
    /// mantienen los trazos de un píxel. Filas idénticas se agrupan sin crear una copia del mapa.
    private func forEachInkRect(_ visit: (CGRect) -> Void) {
        let width = bitmap.size.width, height = bitmap.size.height
        let pixels = bitmap.pixels
        var y = 0
        while y < height {
            let start = y * width
            let row = pixels[start..<(start + width)]
            var end = y + 1
            while end < height && row.elementsEqual(pixels[(end * width)..<((end + 1) * width)]) {
                end += 1
            }
            var x = 0
            while x < width {
                if pixels[start + x] != 0 { x += 1; continue }
                let left = x
                repeat { x += 1 } while x < width && pixels[start + x] == 0
                // El mapa empieza arriba a la izquierda, AppKit y el PDF abajo a la izquierda.
                visit(CGRect(x: left, y: height - end, width: x - left, height: end - y))
            }
            y = end
        }
    }

    var ink: CGRect {
        var extent = CGRect.null
        forEachInkRect { extent = extent.union($0) }
        return extent.applying(CGAffineTransform(scaleX: pixelSize.width, y: pixelSize.height))
    }

    func frame(on paperSize: CGSize, imageable: CGRect, scale: CGFloat = 1,
               pagesAcross: Int = 1, pagesDown: Int = 1) throws -> CGRect {
        guard scale == 1, pagesAcross == 1, pagesDown == 1 else { throw SystemPrintError.invalidScale }
        let paper = CGRect(origin: .zero, size: paperSize)
        guard [paperSize.width, paperSize.height, imageable.size.width, imageable.size.height]
            .allSatisfy({ $0.isFinite && $0 > 0 }),
              imageable.origin.x.isFinite, imageable.origin.y.isFinite else { throw SystemPrintError.invalidPaper }
        // Algunos controladores permiten imprimir sin bordes y devuelven un rectángulo mayor al papel.
        let area = paper.intersection(imageable)
        guard !area.isEmpty else { throw SystemPrintError.invalidPaper }
        let x: CGFloat, y: CGFloat
        switch settings.position {
        case .centered:
            x = max(0, min(area.midX - bounds.midX, paper.width - bounds.width))
            y = max(0, min(area.midY - bounds.midY, paper.height - bounds.height))
        case .topLeft:
            guard settings.validMargins else { throw SystemPrintError.invalidMargins }
            // Se mide desde el papel. El margen mecánico es un mínimo, no se suma al solicitado.
            let left = settings.leftMM * SystemPrintSettings.pointsPerMM
            let top = settings.topMM * SystemPrintSettings.pointsPerMM
            x = max(left, min(area.minX, paper.width - bounds.width))
            y = min(paper.height - top, max(area.maxY, bounds.height)) - bounds.height
        }
        let frame = bounds.offsetBy(dx: x, dy: y)
        // Admití bordes blancos sobre el margen mecánico si toda la tinta queda dentro del área útil.
        let tolerance = 1e-6
        let printable = area.insetBy(dx: -tolerance, dy: -tolerance)
        guard paper.insetBy(dx: -tolerance, dy: -tolerance).contains(frame),
              printable.contains(frame) || printable.contains(ink.offsetBy(dx: x, dy: y)) else {
            throw SystemPrintError.doesNotFit(area.size)
        }
        return frame
    }

    func draw(in context: CGContext) {
        context.saveGState()
        context.setShouldAntialias(false)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        context.scaleBy(x: pixelSize.width, y: pixelSize.height)
        context.setFillColor(gray: 0, alpha: 1)
        // Un rectángulo por franja evita que Quartz redondee los bordes de un trazado
        // compuesto sobre los puntos blancos contiguos al volver a dibujar el PDF.
        forEachInkRect { context.fill($0) }
        context.restoreGState()
    }

    func pdfData() throws -> Data {
        let data = NSMutableData()
        var page = bounds
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: &page, nil) else {
            throw SystemPrintError.pdf
        }
        context.beginPDFPage(nil)
        draw(in: context)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
