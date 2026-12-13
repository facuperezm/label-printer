import Foundation
import LabelCore
import Testing

/// Lector de prueba. Verifica el archivo completo, incluidos los límites entre franjas.
struct ThermalFormatDecoder {
    let width: Int
    let height: Int
    private var pitch: Int { (width + 7) / 8 }

    func pixels(in file: Data, format: ThermalFormat) throws -> [UInt8] {
        let ink: [UInt8]
        switch format {
        case .zpl:
            ink = try zpl(file)
        case .tspl(let resolution):
            ink = try tspl(file, resolution: resolution)
        case .escPOS:
            let header = Array(file.prefix(8))
            try #require(header.count == 8)
            #expect(header.prefix(4) == [0x1D, 0x76, 0x30, 0])
            #expect(word(header, 4) == pitch)
            #expect(word(header, 6) == height)
            ink = Array(file.dropFirst(8))
        case .escPOSGraphics:
            ink = try graphics(Array(file))
        }

        try #require(ink.count == pitch * height)
        var output = [UInt8](repeating: 255, count: width * height)
        for index in ink.indices where ink[index] != 0 {
            let (row, column) = index.quotientAndRemainder(dividingBy: pitch)
            for bit in 0..<8 where ink[index] & (1 << (7 - bit)) != 0 {
                let x = 8 * column + bit
                guard x < width else {
                    Issue.record("Punto negro en el relleno de la fila \(row)")
                    return output
                }
                output[row * width + x] = 0
            }
        }
        return output
    }

    private func zpl(_ file: Data) throws -> [UInt8] {
        let text = try #require(String(data: file, encoding: .ascii))
        let commands = text.split(separator: "^", omittingEmptySubsequences: false)
        #expect(commands.prefix(2) == ["", "XA"])
        #expect(commands.last == "XZ")
        let fields = Array(commands.dropFirst(2).dropLast())
        try #require(!fields.isEmpty && fields.count.isMultiple(of: 3))
        var ink: [UInt8] = []
        for index in stride(from: 0, to: fields.count, by: 3) {
            #expect(fields[index] == "FO0,\(ink.count / pitch)")
            #expect(fields[index + 2] == "FS")
            let field = fields[index + 1].split(separator: ",", omittingEmptySubsequences: false)
            try #require(field.count == 5)
            #expect(field[0] == "GFA")
            let length = try #require(Int(field[1]))
            #expect((1...99_999).contains(length))
            #expect(length.isMultiple(of: pitch))
            #expect(Int(field[2]) == length)
            #expect(Int(field[3]) == pitch)
            let hex = field[4]
            try #require(hex.count == 2 * length)
            var start = hex.startIndex
            while start < hex.endIndex {
                let end = hex.index(start, offsetBy: 2)
                guard let byte = UInt8(hex[start..<end], radix: 16) else {
                    Issue.record("Se esperaba un byte hexadecimal")
                    return []
                }
                ink.append(byte)
                start = end
            }
        }
        return ink
    }

    private func tspl(_ file: Data, resolution: TSPLResolution) throws -> [UInt8] {
        let end = try #require(file.range(of: Data("\r\n".utf8)))
        let size = String(decoding: file[..<end.lowerBound], as: UTF8.self)
        let parts = size.split(separator: ",")
        try #require(parts.count == 2)
        #expect(size.hasPrefix("SIZE ") && parts.allSatisfy { $0.hasSuffix(" mm") })
        let w = try #require(Double(parts[0].dropFirst(5).dropLast(3)))
        let h = try #require(Double(parts[1].dropLast(3)))
        let density = Double(resolution.dotsPerMillimeter)
        #expect(abs(w * density - Double(width)) < 0.025)
        #expect(abs(h * density - Double(height)) < 0.025)

        // Los bytes de la imagen pueden contener comas, CR, LF o ceros.
        let start = Data("CLS\r\nBITMAP 0,0,\(pitch),\(height),0,".utf8)
        let finish = Data("\r\nPRINT 1,1\r\n".utf8)
        let rest = file[end.upperBound...]
        #expect(rest.starts(with: start))
        #expect(rest.suffix(finish.count) == finish)
        return rest.dropFirst(start.count).dropLast(finish.count).map { 255 - $0 }
    }

    private func graphics(_ bytes: [UInt8]) throws -> [UInt8] {
        var ink: [UInt8] = []
        var offset = 0
        while offset < bytes.count {
            try #require(offset + 15 <= bytes.count)
            #expect(bytes[offset..<(offset + 3)] == [0x1D, 0x28, 0x4C])
            let length = word(bytes, offset + 3)
            #expect(bytes[(offset + 5)..<(offset + 11)] == [48, 112, 48, 1, 1, 49])
            #expect(word(bytes, offset + 11) == width)
            let rows = word(bytes, offset + 13)
            try #require(rows > 0 && length == 10 + rows * pitch)
            let end = offset + 5 + length
            try #require(end + 7 <= bytes.count)
            ink.append(contentsOf: bytes[(offset + 15)..<end])
            #expect(bytes[end..<(end + 7)] == [0x1D, 0x28, 0x4C, 2, 0, 48, 50])
            offset = end + 7
        }
        return ink
    }

    private func word(_ bytes: [UInt8], _ offset: Int) -> Int {
        Int(bytes[offset]) + 256 * Int(bytes[offset + 1])
    }
}
