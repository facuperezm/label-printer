import Foundation
import Testing
@testable import LabelCore

// Las direcciones son valores sintéticos. Ninguna prueba enumera interfaces ni abre un transporte.
private func dotted(_ octets: [Int]) -> String {
    octets.map(String.init).joined(separator: ".")
}

func directTestTCP() throws -> DirectTCPPrinter {
    try DirectTCPPrinter(address: dotted([10, 23, 45, 67]))
}

func directTestBLE(_ mode: DirectBLEWrite = .withResponse, chunkSize: Int = 20,
                   delayMS: Int = 20) throws -> DirectBLEPrinter {
    try DirectBLEPrinter(name: "Prueba Á", service: "abcd", characteristic: "abcd0123",
                         writeType: mode, chunkSize: chunkSize, delayMS: delayMS)
}

struct DirectPrintJobTests {
    @Test func privateAndLinkLocalOnly() throws {
        for parts in [[10, 1, 2, 3], [172, 16, 5, 6], [172, 31, 7, 8], [192, 168, 2, 6], [169, 254, 1, 2]] {
            let printer = try DirectTCPPrinter(address: dotted(parts))
            #expect(printer.address == dotted(parts))
            #expect(printer.port == 9100)
        }
        for parts in [[172, 15, 1, 2], [172, 32, 1, 2], [192, 169, 2, 6], [169, 254, 0, 1], [169, 254, 255, 1],
                      [127, 0, 0, 1], [0, 0, 0, 0], [224, 0, 0, 1], [255, 255, 255, 255], [192, 0, 2, 4],
                      [10, 0, 300, 1], [10, 1, 2], [10, 1, 2, 3, 4]] {
            #expect(throws: DirectPrintError.address) { try DirectTCPPrinter(address: dotted(parts)) }
        }
        let input = try directTestTCP().address
        for value in ["", "impresora.local", "::1", "https://" + input, input + ":9100", input + "\0",
                      "0" + input, "+" + input, " " + input, input + "\n", input + "/24", input + "%eth"] {
            #expect(throws: DirectPrintError.address) { try DirectTCPPrinter(address: value) }
        }
        for port in ["0", "65536", "-1", "+80", "", "0x10", " 9100", "01", "91.0", "91\n"] {
            #expect(throws: DirectPrintError.port) { try DirectTCPPrinter(address: input, port: port) }
        }
        #expect(try DirectTCPPrinter(address: input, port: "65535").port == UInt16.max)
    }

    @Test func onlyOneDirectSubnetAndNeverTheMacOrBroadcast() throws {
        let target = try directTestTCP().ip
        let lan = DirectIPv4Interface(address: target - 1, mask: 0xFFFF_FFC0, isLAN: true)
        let other = DirectIPv4Interface(address: target + 128, mask: lan.mask, isLAN: true)
        let tunnel = DirectIPv4Interface(address: target + 1, mask: lan.mask, isLAN: false)
        let overlap = DirectIPv4Interface(address: target + 2, mask: 0xFFFF_FF00, isLAN: true)
        #expect(DirectIPv4Interface.source(for: target, interfaces: [lan, other, tunnel]) == lan.address)
        #expect(DirectIPv4Interface.source(for: target, interfaces: [other, tunnel]) == nil)
        #expect(DirectIPv4Interface.source(for: target, interfaces: [lan, overlap]) == nil)
        #expect(DirectIPv4Interface.source(for: target, interfaces: []) == nil)
        #expect(DirectIPv4Interface.source(for: lan.address, interfaces: [lan]) == nil)
        #expect(DirectIPv4Interface.source(for: target & lan.mask, interfaces: [lan]) == nil)
        #expect(DirectIPv4Interface.source(for: target | ~lan.mask, interfaces: [lan]) == nil)
        let broadcast = target | ~lan.mask
        #expect(DirectIPv4Interface.source(for: broadcast, interfaces: [overlap]) == overlap.address)
        #expect(DirectIPv4Interface.source(for: broadcast, interfaces: [lan, overlap]) == nil)
    }

    @Test func rejectMalformedGATTBeforeConstructingCBUUID() throws {
        let uuid = UUID().uuidString.lowercased()
        let printer = try DirectBLEPrinter(name: "Prueba", service: uuid, characteristic: "aBcd", writeType: .withResponse)
        #expect(printer.service == uuid.uppercased())
        #expect(printer.characteristic == "ABCD")
        for text in ["", "0xF00D", "0000", "00000000", "00000000-0000-0000-0000-000000000000",
                     "xxx3", "12_3", "ABCD\n", " 1234", "１２３４", uuid + "\0", uuid.replacingOccurrences(of: "-", with: "")] {
            #expect(throws: DirectPrintError.service) {
                try DirectBLEPrinter(name: "Prueba", service: text, characteristic: uuid, writeType: .withResponse)
            }
            #expect(throws: DirectPrintError.characteristic) {
                try DirectBLEPrinter(name: "Prueba", service: uuid, characteristic: text, writeType: .withoutResponse)
            }
        }
        for name in ["", " ", " Prueba", "Prueba ", "Pru\neba", "Pru\0eba", String(repeating: "á", count: 125)] {
            #expect(throws: DirectPrintError.name) {
                try DirectBLEPrinter(name: name, service: "abcd", characteristic: uuid, writeType: .withoutResponse)
            }
        }
        for size in [-1, 0, 513] { #expect(throws: DirectPrintError.chunk) { try directTestBLE(chunkSize: size) } }
        for delay in [-1, 0, 1001] { #expect(throws: DirectPrintError.delay) { try directTestBLE(delayMS: delay) } }
        _ = try directTestBLE(chunkSize: 1, delayMS: 1)
        _ = try directTestBLE(chunkSize: 512, delayMS: 1000)
    }

    @Test func advertisedNameMustMatchExactlyAndBeUnique() throws {
        let printer = try directTestBLE()
        var match = DirectBLESelection(printer: printer)
        let first = UUID()
        for other in [nil, "Prueba", "Prueba Á ", "Prueba Á 2", "prueba á", "Prueba A\u{301}"] {
            #expect(match.observe(UUID(), advertisedName: other, connectable: true) == .ignore)
        }
        #expect(match.observe(first, advertisedName: printer.name, connectable: false) == .unavailable)
        #expect(match.observe(first, advertisedName: printer.name, connectable: nil) == .candidate)
        #expect(match.observe(first, advertisedName: printer.name, connectable: true) == .ignore)
        #expect(match.observe(UUID(), advertisedName: printer.name, connectable: true) == .ambiguous)
    }

    @Test(arguments: ThermalOrientation.allCases)
    func oneCopyFromTheReviewedRaster(_ orientation: ThermalOrientation) throws {
        let size = try #require(CanvasSize(width: 37, height: 32))
        let bitmap = try MonochromeBitmap(gray: (0..<size.pixelCount).map { UInt8(truncatingIfNeeded: $0) }, size: size)
        let label = try DirectPrintLabel(bitmap: bitmap, orientation: orientation)
        let reference = ThermalRaster(bitmap: bitmap, orientation: orientation)
        #expect(label.image.width == reference.width && label.image.height == reference.height)
        let formats: [ThermalFormat] = [.zpl, .tspl(resolution: .dpi203), .tspl(resolution: .dpi300),
                                        .tspl(resolution: .dpi600), .escPOS, .escPOSGraphics]
        for format in formats {
            let expected = try reference.data(for: format)
            for destination in [DirectPrintDestination.tcp(try directTestTCP()), .ble(try directTestBLE())] {
                let job = try DirectPrintJob(label: label, format: format, destination: destination)
                #expect(job.bytes == expected)
                #expect(job.byteCount == expected.count)
            }
        }
    }

    @Test func blankCannotBeReviewed() throws {
        let blank = try MonochromeBitmap(gray: Array(repeating: 255, count: CanvasSize.standard.pixelCount))
        #expect(throws: DirectPrintError.blank) { try DirectPrintLabel(bitmap: blank) }
    }

    @Test func preserveESCPOSErrorBeforeThereIsAnyJobToSend() throws {
        let size = try #require(CanvasSize(width: 32, height: 32))
        var gray = [UInt8](repeating: 255, count: size.pixelCount)
        for (index, byte) in [UInt8(0x10), 0x04, 0x01].enumerated() {
            for bit in 0..<8 where byte & (0x80 >> bit) != 0 { gray[index * 8 + bit] = 0 }
        }
        let label = try DirectPrintLabel(bitmap: MonochromeBitmap(gray: gray, size: size))
        for format in [ThermalFormat.escPOS, .escPOSGraphics] {
            for destination in [DirectPrintDestination.tcp(try directTestTCP()), .ble(try directTestBLE())] {
                do {
                    _ = try DirectPrintJob(label: label, format: format, destination: destination)
                    Issue.record("Se aceptó un raster con una orden en tiempo real.")
                } catch ThermalFormatError.realTimeCommandInRaster {
                    #expect(ThermalFormatError.realTimeCommandInRaster.localizedDescription.contains("ESC/POS"))
                }
            }
        }
    }
}
