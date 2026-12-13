import AppKit
import LabelCore
import Testing
@testable import LabelStudio

struct SystemPrintPDFTests {
    /// Una trama de un píxel y marcas asimétricas detectan interpolación, recortes y giros.
    private func pattern(_ size: CanvasSize) throws -> MonochromeBitmap {
        var pixels = [UInt8](repeating: 255, count: size.pixelCount)
        for y in 3..<(size.height - 7) {
            for x in stride(from: 1, to: size.width - 2, by: 2) { pixels[y * size.width + x] = 0 }
        }
        pixels[0] = 0
        pixels[size.width - 1] = 0
        pixels[(size.height - 1) * size.width + 4] = 0
        return try MonochromeBitmap(gray: pixels, size: size)
    }

    private func raster(size: CanvasSize, page: CGRect, draw: (CGContext) -> Void) throws -> [UInt8] {
        var pixels = [UInt8](repeating: 127, count: size.pixelCount)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try #require(CGContext(data: bytes.baseAddress, width: size.width, height: size.height,
                                                  bitsPerComponent: 8, bytesPerRow: size.width,
                                                  space: CGColorSpaceCreateDeviceGray(),
                                                  bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.scaleBy(x: CGFloat(size.width) / page.width, y: CGFloat(size.height) / page.height)
            draw(context)
            context.flush()
        }
        return pixels
    }

    private func checkPDF(_ bitmap: MonochromeBitmap, settings: SystemPrintSettings) throws {
        let label = try SystemPrintLabel(bitmap: bitmap, settings: settings)
        let data = try label.pdfData()
        let provider = try #require(CGDataProvider(data: data as CFData))
        let pdf = try #require(CGPDFDocument(provider))
        #expect(pdf.numberOfPages == 1)
        let page = try #require(pdf.page(at: 1))
        let box = page.getBoxRect(.mediaBox)
        #expect(box.origin == .zero)
        #expect(abs(box.width * 25.4 / 72 - settings.widthMM) < 0.001)
        #expect(abs(box.height * 25.4 / 72 - settings.heightMM) < 0.001)
        #expect(page.getBoxRect(.cropBox) == box)
        #expect(page.rotationAngle == 0)
        let rendered = try raster(size: bitmap.size, page: box) { $0.drawPDFPage(page) }
        let identical = bitmap.pixels == rendered
        #expect(identical)
    }

    @Test func singlePageAtPhysicalSizePreservesOriginalPixels() throws {
        for canvas in [CanvasSize.standard, .short, try #require(CanvasSize(width: 103, height: 279))] {
            try checkPDF(pattern(canvas), settings: SystemPrintSettings(canvas: canvas))
        }
    }

    @Test func maximumCanvasKeepsAllFourCorners() throws {
        let size = try #require(CanvasSize(width: 2048, height: 2048))
        var pixels = [UInt8](repeating: 255, count: size.pixelCount)
        for index in [0, size.width - 1, size.pixelCount - size.width, size.pixelCount - 1] { pixels[index] = 0 }
        let bitmap = try MonochromeBitmap(gray: pixels, size: size)
        try checkPDF(bitmap, settings: .init(canvas: size))
    }

    @Test func thinLinesRemainBlackAndWhiteAtDoubleResolution() throws {
        try checkDoubleResolution(pattern(.standard))
    }

    @Test func denseAlternatingRowsKeepEveryWhiteGapAtDoubleResolution() throws {
        let size = try #require(CanvasSize(width: 96, height: 512))
        let pixels: [UInt8] = (0..<size.pixelCount).map { index in
            (index / size.width + index % size.width).isMultiple(of: 2) ? 0 : 255
        }
        try checkDoubleResolution(MonochromeBitmap(gray: pixels, size: size))
    }

    private func checkDoubleResolution(_ bitmap: MonochromeBitmap) throws {
        let label = try SystemPrintLabel(bitmap: bitmap, settings: .init(canvas: bitmap.size))
        let data = try label.pdfData()
        let provider = try #require(CGDataProvider(data: data as CFData))
        let pdf = try #require(CGPDFDocument(provider))
        let page = try #require(pdf.page(at: 1))
        let enlarged = try #require(CanvasSize(width: 2 * bitmap.size.width, height: 2 * bitmap.size.height))
        let output = try raster(size: enlarged, page: page.getBoxRect(.mediaBox)) { $0.drawPDFPage(page) }
        let exact = output.indices.allSatisfy { i in
            let row = (i / enlarged.width) / 2
            let column = (i % enlarged.width) / 2
            return output[i] == bitmap.pixels[row * bitmap.size.width + column]
        }
        #expect(exact)
    }

    @Test func independentDimensionsDoNotAddPaperMarginsOrChangeThePattern() throws {
        var settings = SystemPrintSettings(canvas: .standard)
        settings.keepsProportions = false
        settings.widthMM = 50.8
        settings.heightMM = 23.25
        settings.position = .topLeft
        settings.leftMM = 12
        settings.topMM = 14
        try checkPDF(pattern(.standard), settings: settings)
    }

    @Test func smallTextRemainsReadableAtFractionalDensity() throws {
        let text = LabelElement(.text(LabelText("Lote 24", size: 12)))
        let bitmap = try LabelRenderer.render(LabelDocument(name: "Prueba", elements: [text]), roll: RollProfile()).bitmap
        #expect(!bitmap.isBlank)
        var draft = SystemPrintDraft(canvas: bitmap.size)
        draft.edit(.density, "11,811")
        try checkPDF(bitmap, settings: draft.settings)
    }

    @Test @MainActor func nativeViewDrawsOneUnflippedPageAtTheComputedOrigin() throws {
        let bitmap = try pattern(.short)
        let label = try SystemPrintLabel(bitmap: bitmap, settings: .init(canvas: bitmap.size))
        let origin = CGPoint(x: 15, y: 30)
        let view = SystemPrintView(label: label, pageOrigin: origin)
        var range = NSRange()
        #expect(view.knowsPageRange(&range))
        #expect(range == NSRange(location: 1, length: 1))
        #expect(view.rectForPage(1) == label.bounds)
        #expect(view.rectForPage(2) == .zero)
        #expect(view.locationOfPrintRect(label.bounds) == origin)
        #expect(!view.isFlipped)
        let rendered = try raster(size: bitmap.size, page: label.bounds) { context in
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            view.draw(view.bounds)
        }
        let differences = zip(bitmap.pixels, rendered).filter { $0 != $1 }.count
        #expect(differences == 0)
    }
}
