import CoreGraphics
import Foundation
import LabelCore
import Testing

struct VariableDataPDFTests {
    private func destination() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
    }

    private func batch(size: CanvasSize = .standard, count: Int = 3) throws -> VariableBatch {
        var roll = RollProfile()
        roll.size = size
        roll.offsetX = -2
        roll.offsetY = 5
        roll.threshold = 158
        let text = LabelElement(.text(LabelText("Número", size: 13, weight: .bold, family: .mono)), y: 49)
        let mark = LabelElement(.line, x: 91, y: 17, width: 7, height: 3)
        return try VariableBatch(document: LabelDocument(name: "Prueba", elements: [mark, text]), roll: roll,
                                 data: VariableDataTable(start: 8, count: count, prefix: "L-", minimumDigits: 2),
                                 assignments: [text.id: VariableDataTable.numberColumn])
    }

    private func pixels(on page: CGPDFPage, canvas: CanvasSize) throws -> [UInt8] {
        let box = page.getBoxRect(.mediaBox)
        var pixels = [UInt8](repeating: 127, count: canvas.pixelCount)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(data: buffer.baseAddress, width: canvas.width, height: canvas.height,
                                                 bitsPerComponent: 8, bytesPerRow: canvas.width,
                                                 space: CGColorSpaceCreateDeviceGray(),
                                                 bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.scaleBy(x: CGFloat(canvas.width) / box.width, y: CGFloat(canvas.height) / box.height)
            context.drawPDFPage(page)
            context.flush()
        }
        return pixels
    }

    private func check(_ url: URL, batch: VariableBatch, density: Double) throws {
        let pdf = try #require(CGPDFDocument(url as CFURL))
        let canvas = batch.roll.size
        #expect(pdf.numberOfPages == batch.data.rowCount)
        var previous: [UInt8]?
        for row in 0..<batch.data.rowCount {
            let page = try #require(pdf.page(at: row + 1))
            let box = page.getBoxRect(.mediaBox)
            #expect(box.origin == .zero)
            #expect(page.getBoxRect(.cropBox) == box)
            #expect(page.rotationAngle == 0)
            #expect(abs(box.width * 25.4 / 72 - Double(canvas.width) / density) < 0.001)
            #expect(abs(box.height * 25.4 / 72 - Double(canvas.height) / density) < 0.001)
            let document = try batch.document(at: row)
            let expected = try LabelRenderer.render(document, roll: batch.roll).bitmap
            let actual = try pixels(on: page, canvas: canvas)
            #expect(zip(actual, expected.pixels).allSatisfy { $0 == $1 })
            #expect(previous != actual)
            previous = actual
        }
    }

    @Test func pdfPreservesPageOrderPhysicalSizeAndCalibratedPixels() throws {
        let url = destination()
        defer { try? FileManager.default.removeItem(at: url) }
        let labels = try batch()
        var progress: [Int] = []
        try labels.exportPDF(to: url) { progress.append($0) }
        #expect(progress == [1, 2, 3])
        try check(url, batch: labels, density: 8)
        let portrait = try batch(size: #require(CanvasSize(width: 103, height: 279)), count: 2)
        try portrait.exportPDF(to: url, dotsPerMillimeter: 11.811)
        try check(url, batch: portrait, density: 11.811)
    }

    @Test func reviewCollectsMultipleWarningsAndOnlyAffectedRows() throws {
        let a = LabelElement(.text(LabelText("A", size: 18)), x: 80)
        let b = LabelElement(.text(LabelText("B", size: 18)), x: 156)
        let line = LabelElement(.line, x: 120, width: 10)
        let data = try VariableCSV(data: Data("Título\nA\nWWWWWWWWWWWWWWWWWWWW\n\"\"\nZ".utf8)).table()
        let batch = try VariableBatch(document: LabelDocument(name: "Control", elements: [a, b, line]),
                                      roll: RollProfile(), data: data, assignments: [a.id: "Título"])
        var progress: [Int] = []
        let issues = try batch.review { progress.append($0) }
        #expect(progress == [1, 2, 3, 4])
        #expect(issues.map(\.row) == [1, 2])
        let overlap = try #require(issues.first)
        #expect(overlap.warnings.contains(.clipped))
        #expect(overlap.warnings.contains(.overlappingText))
        #expect(overlap.warnings.contains(.touchesRule))
        #expect(try batch.preview(at: 1).label.clipped == [a.id])
        #expect(issues.last?.warnings == [.emptyValue])
    }

    @Test func reviewChecksImageFramesAndBlankRowsRemainInThePDF() throws {
        let text = LabelElement(.text(LabelText("A")))
        let data = try VariableCSV(data: Data("A\n\"\"\nB".utf8)).table()
        let document = LabelDocument(name: "Prueba", elements: [text])
        let original = try VariableBatch(document: document, roll: RollProfile(), data: data, assignments: [text.id: "A"])
        #expect(try original.preview(at: 0).warnings == [.blank])
        let url = destination()
        defer { try? FileManager.default.removeItem(at: url) }
        try original.exportPDF(to: url)
        try check(url, batch: original, density: 8)
        let asset = try original.preview(at: 1).label.bitmap.png()
        let image = LabelElement(.image(asset), width: 48, height: 24)
        let combined = try VariableBatch(document: LabelDocument(name: "Con imagen", elements: [image, text]),
                                         roll: RollProfile(), data: data, assignments: [text.id: "A"])
        #expect(try combined.preview(at: 1).warnings.contains(.touchesImage))
    }

    @Test func invalidDensityAndRenderFailureDoNotReplaceTheDestination() throws {
        let url = destination()
        let old = Data("Conservar".utf8)
        try old.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let labels = try batch()
        for density in [Double.nan, .infinity, -1, 0, 0.9, 64.01] {
            #expect(throws: VariablePDFError.invalidDensity) {
                try labels.exportPDF(to: url, dotsPerMillimeter: density)
            }
        }
        let text = LabelElement(.text(LabelText("A")))
        let invalid = LabelDocument(name: "Error", elements: [text, LabelElement(.image(Data([0, 1])))])
        let failed = try VariableBatch(document: invalid, roll: RollProfile(), data: labels.data,
                                       assignments: [text.id: VariableDataTable.numberColumn])
        #expect(throws: BitmapError.self) { try failed.exportPDF(to: url) }
        #expect(try Data(contentsOf: url) == old)
        #expect(throws: VariablePDFError.invalidDestination) {
            try labels.exportPDF(to: FileManager.default.temporaryDirectory)
        }
    }

    @Test func cancellationAlsoProtectsTheDestinationAfterTheLastPage() async throws {
        let url = destination()
        let old = Data("Conservar".utf8)
        try old.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let labels = try batch()
        for stop in [1, labels.data.rowCount] {
            let task = Task.detached {
                try labels.exportPDF(to: url) { done in
                    if done == stop { withUnsafeCurrentTask { $0?.cancel() } }
                }
            }
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(try Data(contentsOf: url) == old)
        }
    }

    @Test func reviewStopsWhenTheSelectionChanges() async throws {
        let labels = try batch(count: 50)
        let task = Task.detached {
            var completed = 0
            do {
                _ = try labels.review { progress in
                    completed = progress
                    if progress == 3 { withUnsafeCurrentTask { $0?.cancel() } }
                }
                return -1
            } catch is CancellationError {
                return completed
            }
        }
        #expect(try await task.value == 3)
    }
}
