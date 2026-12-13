import CoreGraphics
import Foundation
import ImageIO
import LabelCore
import Testing
import Vision

struct CodeSymbolTests {
    @Test(arguments: CanvasSize.allCases)
    func qrPreservesUTF8AndQuietZone(_ size: CanvasSize) throws {
        let text = "Té 🍋"
        let qr = try CodeSymbol(kind: .qr, text: text, size: size)
        #expect(qr.pixelsPerModule == 3)
        #expect(qr.element.width == 87 && qr.element.height == 87)
        #expect(qr.warning == nil)
        try checkImage(qr, kind: .qr)
        try read(qr, as: .qr, expected: text)
    }

    @Test(arguments: CanvasSize.allCases)
    func barcodePreservesLeadingZerosAndQuietZone(_ size: CanvasSize) throws {
        let text = "001234"
        let code = try CodeSymbol(kind: .code128, text: text, size: size)
        #expect(code.pixelsPerModule == 2)
        #expect(code.element.width == 176)
        #expect(code.warning == nil)
        try checkImage(code, kind: .code128)
        try read(code, as: .code128, expected: text)
    }

    @Test func visionReadsDenseCodesAtNativeResolution() throws {
        let text = "https://example.org/catalogo/yerba"
        let qr = try CodeSymbol(kind: .qr, text: text, size: .short)
        #expect(qr.pixelsPerModule == 2)
        try checkImage(qr, kind: .qr)
        try read(qr, as: .qr, expected: text)
        let item = "ABC-1234"
        let barcode = try CodeSymbol(kind: .code128, text: item, size: .standard)
        #expect(barcode.pixelsPerModule == 1)
        #expect(barcode.warning?.contains("1 px") == true)
        #expect(barcode.warning?.contains("\(barcode.element.width * 2) px") == true)
        let wider = try #require(CanvasSize(width: barcode.element.width * 2, height: 96))
        let enlarged = try CodeSymbol(kind: .code128, text: item, size: wider)
        #expect(enlarged.pixelsPerModule == 2 && enlarged.warning == nil)
        try read(barcode, as: .code128, expected: item)
    }

    @Test func preservesSignificantWhitespaceAndCombiningMarks() throws {
        let multiline = "Cafe\u{301}\nLote 8"
        let qr = try CodeSymbol(kind: .qr, text: multiline, size: .standard)
        try read(qr, as: .qr, expected: multiline)
        let padded = "  Lote 8  "
        let barcode = try CodeSymbol(kind: .code128, text: padded, size: .standard)
        try read(barcode, as: .code128, expected: padded)
    }

    @Test func rejectsBlankInvalidOrExcessiveInput() {
        for kind in CodeSymbol.Kind.allCases {
            for text in ["", "  ", "\t \n"] {
                #expect(throws: CodeSymbolError.empty) {
                    try CodeSymbol(kind: kind, text: text, size: .standard)
                }
            }
            #expect(throws: CodeSymbolError.tooLong(kind)) {
                try CodeSymbol(kind: kind, text: String(repeating: "9", count: 100_000), size: .standard)
            }
        }
        for text in ["café", "año", "🍋", "A\nB", "AB\t", "\u{7f}", "1\0"] {
            #expect(throws: CodeSymbolError.unsupportedCharacters) {
                try CodeSymbol(kind: .code128, text: text, size: .standard)
            }
        }
    }

    @Test func capacityDependsOnEncodedModules() throws {
        // La misma cantidad de dígitos y letras puede producir anchos distintos.
        let numbers = try CodeSymbol(kind: .code128, text: "123456789012", size: .short)
        #expect(numbers.element.width == 121)
        #expect(throws: CodeSymbolError.barcodeTooWide(width: 188)) {
            try CodeSymbol(kind: .code128, text: "ABCDEFGHIJKL", size: .short)
        }
        let letters = try CodeSymbol(kind: .code128, text: "ABCDEFGHIJKL", size: .standard)
        #expect(letters.element.width == 187)
        #expect(throws: CodeSymbolError.barcodeTooWide(width: 232)) {
            try CodeSymbol(kind: .code128, text: "ABCDEFGHIJKLMNOP", size: .standard)
        }
        let dense = try CodeSymbol(kind: .qr, text: String(repeating: "a", count: 84), size: .standard)
        #expect(dense.element.width == 90)
        #expect(throws: CodeSymbolError.qrTooLarge(side: 98)) {
            try CodeSymbol(kind: .qr, text: String(repeating: "a", count: 85), size: .standard)
        }
        let digits = try CodeSymbol(kind: .qr, text: String(repeating: "1", count: 202), size: .standard)
        #expect(digits.element.width == 90)
        #expect(throws: CodeSymbolError.tooLong(.qr)) {
            try CodeSymbol(kind: .qr, text: String(repeating: "a", count: 2332), size: .standard)
        }
    }

    @Test func distinguishesFormatLimitsFromCanvasLimits() throws {
        let large = try #require(CanvasSize(width: 370, height: 370))
        let qr = try CodeSymbol(kind: .qr, text: String(repeating: "1", count: 5596), size: large)
        #expect(qr.element.width == 370 && qr.pixelsPerModule == 2)
        let wide = try #require(CanvasSize(width: 2048, height: 96))
        let code = try CodeSymbol(kind: .code128, text: String(repeating: "A", count: 181), size: wide)
        #expect(code.element.width == 2046 && code.pixelsPerModule == 1)
        #expect(throws: CodeSymbolError.tooLong(.code128)) {
            try CodeSymbol(kind: .code128, text: String(repeating: "A", count: 182), size: wide)
        }
    }

    @Test func handlesSmallOddAndLargeCanvases() throws {
        let tiny = try #require(CanvasSize(width: 32, height: 32))
        #expect(throws: CodeSymbolError.qrTooLarge(side: 58)) {
            try CodeSymbol(kind: .qr, text: "A", size: tiny)
        }
        #expect(throws: CodeSymbolError.barcodeTooWide(width: 66)) {
            try CodeSymbol(kind: .code128, text: "A", size: tiny)
        }
        let odd = try #require(CanvasSize(width: 77, height: 96))
        #expect(throws: CodeSymbolError.barcodeTooWide(width: 78)) {
            try CodeSymbol(kind: .code128, text: "AB", size: odd)
        }
        let exact = try #require(CanvasSize(width: 78, height: 96))
        try checkPlacement(CodeSymbol(kind: .code128, text: "AB", size: exact), size: exact)
        for (width, height) in [(58, 58), (87, 87), (89, 145), (391, 97), (2048, 2048)] {
            let size = try #require(CanvasSize(width: width, height: height))
            let qr = try CodeSymbol(kind: .qr, text: "A", size: size)
            #expect(qr.element.width == qr.element.height)
            #expect(qr.element.width == 29 * qr.pixelsPerModule)
            try checkPlacement(qr, size: size)
        }
        let strip = try #require(CanvasSize(width: 2048, height: 32))
        let code = try CodeSymbol(kind: .code128, text: "ABC123", size: strip)
        #expect(code.pixelsPerModule >= 2)
        try checkPlacement(code, size: strip)
    }

    @Test func previewUsesTheActiveRollAndSurvivesEncoding() throws {
        var roll = RollProfile()
        roll.size = try #require(CanvasSize(width: 117, height: 117))
        for offset in [(0, 0), (-8, 12), (16, -3)] {
            roll.offsetX = offset.0
            roll.offsetY = offset.1
            let code = try CodeSymbol(kind: .qr, text: "A", roll: roll)
            let data = try JSONEncoder().encode(code.element)
            let copy = try JSONDecoder().decode(LabelElement.self, from: data)
            #expect(code.element == copy)
            let output = try LabelRenderer.render(LabelDocument(name: "Prueba", elements: [copy]), roll: roll)
            #expect(output.warning == nil)
            #expect(output.bitmap == code.bitmap)
            #expect(output.bounds[copy.id] == CGRect(x: 0, y: 0, width: 116, height: 116))
        }
    }

    private func checkPlacement(_ code: CodeSymbol, size: CanvasSize) throws {
        var roll = RollProfile()
        roll.size = size
        let doc = LabelDocument(name: "Prueba", elements: [code.element])
        let output = try LabelRenderer.render(doc, roll: roll)
        #expect(output.warning == nil)
        #expect(output.bitmap == code.bitmap)
        let frame = try #require(output.bounds[code.element.id])
        #expect(abs(frame.midX - CGFloat(size.width) / 2) <= 0.5)
        #expect(abs(frame.midY - CGFloat(size.height) / 2) <= 0.5)
    }

    private func checkImage(_ code: CodeSymbol, kind: CodeSymbol.Kind) throws {
        guard case .image(let data) = code.element.content else {
            Issue.record("Se esperaba una imagen.")
            return
        }
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let width = image.width, height = image.height
        #expect(width == code.element.width && height == code.element.height)
        try #require(image.bitsPerPixel == 8)
        let bytes = try #require(image.dataProvider?.data) as Data
        let unit = code.pixelsPerModule
        let row = image.bytesPerRow
        let ink = (0..<(width * height)).filter { bytes[$0 / width * row + $0 % width] == 0 }
        let minX = try #require(ink.map { $0 % width }.min())
        let maxX = try #require(ink.map { $0 % width }.max())
        let minY = try #require(ink.first) / width
        let maxY = try #require(ink.last) / width
        #expect(minX == (kind == .qr ? 4 : 10) * unit)
        #expect(width - 1 - maxX == minX)
        #expect(minY > 0 && height - 1 - maxY == minY)
        if kind == .qr { #expect(minY == minX) }
        for y in 0..<height {
            let sampleY = kind == .qr ? y / unit * unit : minY
            let inBars = (minY...maxY).contains(y)
            let crisp = (0..<width).allSatisfy { x in
                let pixel = bytes[y * row + x]
                let sample = inBars ? bytes[sampleY * row + x / unit * unit] : 255
                return (pixel == 0 || pixel == 255) && pixel == sample
            }
            try #require(crisp, "La fila \(y) tiene grises o módulos partidos.")
        }
        try checkPlacement(code, size: code.bitmap.size)
        var roll = RollProfile()
        roll.size = code.bitmap.size
        for threshold: UInt8 in [1, 255] {
            roll.threshold = threshold
            let doc = LabelDocument(name: "Prueba", elements: [code.element])
            let result = try LabelRenderer.render(doc, roll: roll)
            #expect(result.bitmap == code.bitmap)
        }
    }

    // Vision recibe el mapa final del editor, sin ampliarlo ni retocarlo.
    private func read(_ code: CodeSymbol, as type: VNBarcodeSymbology, expected: String) throws {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [type]
        let handler = VNImageRequestHandler(cgImage: try code.bitmap.image())
        try handler.perform([request])
        let match = try #require(request.results?.first)
        #expect(match.symbology == type)
        let decoded = try #require(match.payloadStringValue)
        #expect(decoded.utf8.elementsEqual(expected.utf8))
    }
}
