import Foundation

/// Binary L11 for die-cut labels. The two blocks have a required delay between them.
public struct L11Job: Sendable, Equatable {
    public let preamble: Data
    public let payload: Data
    public var byteCount: Int { preamble.count + payload.count }

    public init(bitmap: MonochromeBitmap) {
        preamble = Data(repeating: 0, count: 15) + [0x10, 0xFF, 0xF1, 0x02]
        let x = bitmap.size.bytesPerPrinterRow
        let y = bitmap.size.width
        var bytes = Data([0x1D, 0x76, 0x30, 0x00, UInt8(x & 255), UInt8(x >> 8),
                          UInt8(y & 255), UInt8(y >> 8)])
        bytes.append(bitmap.printerRaster())
        bytes.append(contentsOf: [0x1D, 0x0C, 0x10, 0xFF, 0xF1, 0x45])
        payload = bytes
    }
}
