import CoreGraphics
import Foundation
import LabelCore
import Testing

struct ThermalFormatTests {
    private let formats: [ThermalFormat] = [.zpl, .tspl(resolution: .dpi203), .escPOS, .escPOSGraphics]

    @Test(arguments: ThermalOrientation.allCases)
    func decodeEveryPixelAndPreview(_ orientation: ThermalOrientation) throws {
        let odd = try #require(CanvasSize(width: 33, height: 39))
        for size in [CanvasSize.standard, .short, odd] {
            let gray = (0..<size.pixelCount).map { UInt8(truncatingIfNeeded: $0 * 37 + $0 / size.width * 11) }
            let bitmap = try MonochromeBitmap(gray: gray, size: size, threshold: 91)
            let raster = ThermalRaster(bitmap: bitmap, orientation: orientation)

            // Girar la matriz por columnas, sin reutilizar las coordenadas del codificador.
            var expected = bitmap.pixels
            var w = size.width, h = size.height
            for _ in 0..<(orientation.rawValue / 90) {
                var next: [UInt8] = []
                for x in 0..<w {
                    for y in (0..<h).reversed() { next.append(expected[y * w + x]) }
                }
                expected = next
                swap(&w, &h)
            }
            #expect(raster.width == w)
            #expect(raster.height == h)
            #expect(raster.bytesPerRow == (w + 7) / 8)
            let decoder = ThermalFormatDecoder(width: w, height: h)
            for format in formats {
                let decoded = try decoder.pixels(in: raster.data(for: format), format: format)
                #expect(decoded == expected, "Falló la reconstrucción de \(format)")
            }

            let image = try raster.image()
            #expect(image.width == w && image.height == h)
            #expect(!image.shouldInterpolate)
            var preview = [UInt8](repeating: 127, count: w * h)
            try preview.withUnsafeMutableBytes { buffer in
                let context = try #require(CGContext(data: buffer.baseAddress, width: w, height: h,
                                                     bitsPerComponent: 8, bytesPerRow: w,
                                                     space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
                context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            #expect(preview == expected)
        }
    }

    @Test func headersAndLeftmostBit() throws {
        var gray = [UInt8](repeating: 255, count: 228 * 96)
        for index in [0, 7, 9, 227, 228] { gray[index] = 0 }
        let raster = try ThermalRaster(bitmap: MonochromeBitmap(gray: gray))
        let zpl = try raster.data(for: .zpl)
        #expect(zpl.starts(with: "^XA^FO0,0^GFA,2784,2784,29,8140".utf8))
        #expect(zpl.suffix(6) == Data("^FS^XZ".utf8))

        let classic = try raster.data(for: .escPOS)
        #expect(classic.count == 8 + 29 * 96)
        #expect(classic.prefix(10) == Data([0x1D, 0x76, 0x30, 0, 29, 0, 96, 0, 0x81, 0x40]))
        #expect(classic[8 + 28] == 0x10)
        #expect(classic[8 + 29] == 0x80)
        let graphics = try raster.data(for: .escPOSGraphics)
        #expect(graphics.prefix(15) == Data([0x1D, 0x28, 0x4C, 0xEA, 0x0A, 48, 112, 48, 1, 1, 49, 228, 0, 96, 0]))

        let tspl = try raster.data(for: .tspl(resolution: .dpi203))
        let header = Data("SIZE 28.5 mm,12 mm\r\nCLS\r\nBITMAP 0,0,29,96,0,".utf8)
        #expect(tspl.starts(with: header))
        #expect(tspl[header.count] == 0x7E)
        #expect(tspl[header.count + 28] == 0xEF)
        #expect(tspl[header.count + 29] == 0x7F)
    }

    @Test func tsplNominalResolutionOnlyChangesSize() throws {
        let bitmap = try MonochromeBitmap(gray: Array(repeating: 0, count: 176 * 96), size: .short)
        let raster = ThermalRaster(bitmap: bitmap, orientation: .clockwise)
        for (resolution, size) in [(TSPLResolution.dpi203, "12 mm,22 mm"),
                                   (.dpi300, "8 mm,14.667 mm"), (.dpi600, "4 mm,7.334 mm")] {
            let file = try raster.data(for: .tspl(resolution: resolution))
            let header = Data("SIZE \(size)\r\nCLS\r\nBITMAP 0,0,12,176,0,".utf8)
            let expected = header + Data(repeating: 0, count: 12 * 176) + Data("\r\nPRINT 1,1\r\n".utf8)
            #expect(file == expected)
        }
    }

    @Test func arbitraryBinaryDataStaysInTheImage() throws {
        let size = try #require(CanvasSize(width: 64, height: 32))
        let firstRow: [UInt8] = [0, 13, 10, 0x2C, 0x1B, 0x1D, 0xFF, 0x80]
        let gray = firstRow.flatMap { byte in
            (0..<8).map { bit -> UInt8 in byte & (0x80 >> bit) == 0 ? 0 : 255 }
        } + [UInt8](repeating: 255, count: size.pixelCount - 64)
        let bitmap = try MonochromeBitmap(gray: gray, size: size)
        let format = ThermalFormat.tspl(resolution: .dpi300)
        let file = try ThermalRaster(bitmap: bitmap).data(for: format)
        let decoder = ThermalFormatDecoder(width: 64, height: 32)
        #expect(try decoder.pixels(in: file, format: format) == gray)
    }

    @Test func escPOSDetectsRealTimeOperationsEvenAcrossRows() throws {
        let size = try #require(CanvasSize(width: 32, height: 32))
        let commands: [[UInt8]] = [
            [0x10, 0x04, 1], [0x10, 0x04, 8, 3], [0x10, 0x05, 2],
            [0x10, 0x14, 1, 0, 1], [0x10, 0x14, 2, 1, 8],
        ]
        for command in commands {
            // El primer byte cae al final de una fila de cuatro bytes.
            var gray = [UInt8](repeating: 255, count: size.pixelCount)
            for (index, byte) in command.enumerated() {
                for bit in 0..<8 where byte & (0x80 >> bit) != 0 {
                    gray[24 + index * 8 + bit] = 0
                }
            }
            let raster = try ThermalRaster(bitmap: MonochromeBitmap(gray: gray, size: size))
            for format in [ThermalFormat.escPOS, .escPOSGraphics] {
                #expect(throws: ThermalFormatError.realTimeCommandInRaster) {
                    try raster.data(for: format)
                }
            }
            let decoder = ThermalFormatDecoder(width: 32, height: 32)
            #expect(try decoder.pixels(in: raster.data(for: .zpl), format: .zpl) == gray)
        }
    }

    @Test func escPOSAllowsAnIsolatedControlByteAndChecksTheHeaderBoundary() throws {
        let size = try #require(CanvasSize(width: 32, height: 1040))
        var gray = [UInt8](repeating: 255, count: size.pixelCount)
        gray[gray.count - 5] = 0
        let safe = try ThermalRaster(bitmap: MonochromeBitmap(gray: gray, size: size))
        #expect(try safe.data(for: .escPOS).last == 0x10)
        // El alto termina en 10 04. Un 01 como primer byte completaría DLE EOT.
        gray[7] = 0
        let ambiguous = try ThermalRaster(bitmap: MonochromeBitmap(gray: gray, size: size))
        #expect(throws: ThermalFormatError.realTimeCommandInRaster) {
            try ambiguous.data(for: .escPOS)
        }
    }

    @Test func whiteBlackAndEveryPaddingLength() throws {
        for width in 32...39 {
            let size = try #require(CanvasSize(width: width, height: 32))
            for color: UInt8 in [0, 255] {
                let gray = [UInt8](repeating: color, count: size.pixelCount)
                let raster = try ThermalRaster(bitmap: MonochromeBitmap(gray: gray, size: size))
                let decoder = ThermalFormatDecoder(width: width, height: 32)
                for format in formats {
                    let pixels = try decoder.pixels(in: raster.data(for: format), format: format)
                    #expect(pixels == gray)
                }
            }
        }
    }

    @Test func completeRowsAtFieldLengthLimits() throws {
        // 123 × 813 = 99.999, el límite exacto de ^GF. La fila adicional va en otro campo.
        for height in [813, 814] {
            let size = try #require(CanvasSize(width: 981, height: height))
            let gray = [UInt8](repeating: 0, count: size.pixelCount)
            let raster = try ThermalRaster(bitmap: MonochromeBitmap(gray: gray, size: size))
            let file = try raster.data(for: .zpl)
            let header = Data("^XA^FO0,0^GFA,99999,99999,123,".utf8)
            #expect(file.starts(with: header))
            let extra = Data("^FS^FO0,813^GFA,123,123,123,".utf8)
            #expect((file.range(of: extra) != nil) == (height == 814))
            let framing = header.count + "^FS^XZ".utf8.count + (height == 814 ? extra.count : 0)
            #expect(file.count == 2 * 123 * height + framing)
        }

        // 67 × 978 + 10 = 65.536, un byte más que la longitud de 16 bits de GS ( L.
        let size = try #require(CanvasSize(width: 535, height: 978))
        var gray = [UInt8](repeating: 255, count: size.pixelCount)
        gray[gray.count - 1] = 0
        let raster = try ThermalRaster(bitmap: MonochromeBitmap(gray: gray, size: size))
        let file = try raster.data(for: .escPOSGraphics)
        #expect(file.count == 67 * 978 + 2 * 22)
        let decoder = ThermalFormatDecoder(width: 535, height: 978)
        #expect(try decoder.pixels(in: file, format: .escPOSGraphics) == gray)
    }

    @Test func maximumCanvasKeepsBandBoundariesAndHighBytes() throws {
        let size = try #require(CanvasSize(width: 2048, height: 2048))
        var gray = [UInt8](repeating: 255, count: size.pixelCount)
        for y in 0..<size.height {
            gray[y * size.width + y] = 0
            gray[y * size.width + size.width - 1] = 0
        }
        let raster = try ThermalRaster(bitmap: MonochromeBitmap(gray: gray, size: size))
        let decoder = ThermalFormatDecoder(width: 2048, height: 2048)
        for format in formats {
            let file = try raster.data(for: format)
            if format == .escPOS {
                #expect(file.prefix(8) == Data([0x1D, 0x76, 0x30, 0, 0, 1, 0, 8]))
            }
            let decoded = try decoder.pixels(in: file, format: format)
            #expect(decoded.elementsEqual(gray), "Se perdió una fila de \(format)")
        }
    }
}
