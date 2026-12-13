import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import LabelCore

struct RendererTests {
    @Test(arguments: LabelTemplate.allCases)
    func templatesUseCalibratedCoordinates(_ template: LabelTemplate) throws {
        let doc = template.document
        let output = try LabelRenderer.render(doc, roll: RollProfile())
        #expect(output.warning == nil)
        let expectedY: [CGFloat]
        switch template {
        case .travel: expectedY = [25, 53, 79]
        case .vichy: expectedY = [24, 51, 79]
        case .althea: expectedY = [24, 52, 79]
        case .orbit, .pantry, .inventory:
            #expect(doc.elements.count == 5)
            #expect(output.bounds.count == 5)
            #expect(!output.bitmap.isBlank)
            #expect(L11Job(bitmap: output.bitmap).byteCount == 2769)
            if let path = ProcessInfo.processInfo.environment["LABEL_FIXTURES"] {
                try output.bitmap.png().write(to: URL(fileURLWithPath: path).appendingPathComponent(template.rawValue + ".png"))
            }
            return
        }
        for i in 0..<3 {
            let bounds = try #require(output.bounds[doc.elements[i].id])
            #expect(abs(bounds.midY - expectedY[i]) <= 0.5)
            #expect(abs(bounds.midX - 118) <= 0.5)
            if i == 0 && template == .vichy { #expect(abs(bounds.width - 198) < 3) }
        }
        for (index, x) in [(3, 23), (4, 195)] {
            #expect(output.bounds[doc.elements[index].id] == CGRect(x: x, y: 78, width: 18, height: 2))
            for y in 77...80 {
                for column in (x - 1)...(x + 18) {
                    let value = output.bitmap.pixels[y * 228 + column]
                    let black = (x..<(x + 18)).contains(column) && (78...79).contains(y)
                    #expect(value == (black ? 0 : 255))
                }
            }
        }
        let job = L11Job(bitmap: output.bitmap)
        #expect(job.byteCount == 2769)
        let image = try output.bitmap.image()
        #expect(!image.shouldInterpolate)
        #expect(image.width == 228 && image.height == 96)
        if let path = ProcessInfo.processInfo.environment["LABEL_FIXTURES"] {
            let file = URL(fileURLWithPath: path).appendingPathComponent(template.rawValue + ".png")
            try output.bitmap.png().write(to: file)
        }
    }

    @Test func calibrationIsAppliedExactlyOnce() throws {
        let doc = LabelTemplate.travel.document
        var roll = RollProfile()
        let calibrated = try LabelRenderer.render(doc, roll: roll)
        roll.offsetX = 0
        roll.offsetY = 0
        let original = try LabelRenderer.render(doc, roll: roll)
        let originalInk = original.bitmap.pixels.indices.filter { original.bitmap.pixels[$0] == 0 }
        let shiftedInk = calibrated.bitmap.pixels.indices.filter { calibrated.bitmap.pixels[$0] == 0 }
        #expect(originalInk.map { $0 + 3 * 228 + 4 } == shiftedInk)
    }

    @Test func warnsAboutCroppingAndRuleOverlap() throws {
        var doc = LabelTemplate.travel.document
        doc.elements[2].content = .text(LabelText(String(repeating: "X", count: 30), size: 18))
        let preview = try LabelRenderer.render(doc, roll: RollProfile())
        #expect(preview.clipped == [doc.elements[2].id])
        #expect(preview.touchesRule)
        let blank = try LabelRenderer.render(LabelDocument(name: "Vacía"), roll: RollProfile())
        #expect(blank.bitmap.isBlank)
    }

    @Test func markerHasTopLeftOrientationAndCenterCross() throws {
        let doc = LabelTemplate.calibration(size: .standard)
        let bitmap = try LabelRenderer.render(doc, roll: RollProfile()).bitmap
        #expect(bitmap.pixels[23 * 228 + 24] == 0)
        #expect(bitmap.pixels[79 * 228 + 24] == 255)
        #expect(bitmap.pixels[51 * 228 + 118] == 0)
    }

    @Test func imageImportAndExportPreserveOrientation() throws {
        let doc = LabelTemplate.calibration(size: .standard)
        let bitmap = try LabelRenderer.render(doc, roll: RollProfile()).bitmap
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        try bitmap.png().write(to: url)
        var element = try LabelRenderer.importImage(from: url, size: .standard)
        #expect(element.height <= 72)
        element.width = 228
        element.height = 96
        element.x -= 4
        element.y -= 3
        let copy = try LabelRenderer.render(LabelDocument(name: "PNG", elements: [element]), roll: RollProfile())
        #expect(copy.bitmap.pixels == bitmap.pixels)
    }
}
