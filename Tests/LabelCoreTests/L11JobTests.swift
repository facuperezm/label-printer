import Foundation
import Testing
@testable import LabelCore

struct L11JobTests {
    let white = [UInt8](repeating: 255, count: 228 * 96)

    @Test func whiteLabelMatchesReference() throws {
        let bitmap = try MonochromeBitmap(gray: white)
        let job = L11Job(bitmap: bitmap)
        #expect(bitmap.isBlank)
        #expect(job.byteCount == 2769)
        #expect(job.preamble.count == 19)
        #expect(job.preamble == Data(repeating: 0, count: 15) + [0x10, 0xFF, 0xF1, 0x02])
        #expect(job.payload.count == 2750)
        #expect(job.payload.prefix(8) == Data([0x1D, 0x76, 0x30, 0, 0x0C, 0, 0xE4, 0]))
        #expect(job.payload.dropFirst(8).dropLast(6) == Data(repeating: 0, count: 2736))
        #expect(job.payload.suffix(6) == Data([0x1D, 0x0C, 0x10, 0xFF, 0xF1, 0x45]))
    }

    @Test func fullBlack() throws {
        let bitmap = try MonochromeBitmap(gray: Array(repeating: 0, count: white.count))
        #expect(!bitmap.isBlank)
        #expect(bitmap.printerRaster() == Data(repeating: 0xFF, count: 2736))
    }

    @Test(arguments: [(0, 0, 11, 0x01), (0, 95, 0, 0x80), (227, 0, 2735, 0x01),
                      (227, 95, 2724, 0x80), (15, 77, 182, 0x20)])
    func isolatedPixel(x: Int, y: Int, index: Int, mask: Int) throws {
        var gray = white
        gray[y * 228 + x] = 0
        var expected = Data(repeating: 0, count: 2736)
        expected[index] = UInt8(mask)
        let bitmap = try MonochromeBitmap(gray: gray)
        #expect(bitmap.printerRaster() == expected)
    }

    @Test func strictThresholdAndBitOrder() throws {
        var gray = white
        for i in 0..<8 { gray[(95 - i) * 228] = i.isMultiple(of: 2) ? 129 : 130 }
        let regular = try MonochromeBitmap(gray: gray)
        let darker = try MonochromeBitmap(gray: gray, threshold: 145)
        #expect(regular.printerRaster().first == 0xAA)
        #expect(darker.printerRaster().first == 0xFF)
        #expect(regular.pixels[95 * 228] == 0)
        #expect(regular.pixels[94 * 228] == 255)
    }

    @Test func rejectIncorrectImageLength() {
        for count in [0, white.count - 1, white.count + 1, white.count * 4] {
            #expect(throws: BitmapError.invalidImageSize) {
                try MonochromeBitmap(gray: Array(repeating: 255, count: count))
            }
        }
    }

    @Test func shortLabelUsesItsOwnHeader() throws {
        let job = try L11Job(bitmap: MonochromeBitmap(gray: Array(repeating: 255, count: 176 * 96), size: .short))
        #expect(job.payload.prefix(8) == Data([0x1D, 0x76, 0x30, 0, 12, 0, 0xB0, 0]))
        #expect(job.byteCount == 176 * 12 + 33)
    }
}
