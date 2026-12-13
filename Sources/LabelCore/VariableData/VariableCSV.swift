import Foundation

/// Keeps the bounded input in memory so changing separators never reopens the file.
public struct VariableCSV: Sendable {
    public enum Delimiter: CaseIterable, Sendable {
        case automatic, comma, semicolon, tab

        fileprivate var byte: UInt8? {
            switch self {
            case .automatic: nil
            case .comma: 44
            case .semicolon: 59
            case .tab: 9
            }
        }
    }

    public static let maxBytes = 4 * 1_024 * 1_024
    public static let maxColumns = 64
    public static let maxFieldBytes = 4_096
    private let bytes: [UInt8]

    public init(data: Data) throws {
        guard data.count <= Self.maxBytes else { throw VariableCSVError.fileTooLarge }
        guard !data.contains(0), String(data: data, encoding: .utf8) != nil else {
            throw VariableCSVError.invalidEncoding
        }
        let bom = data.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
        bytes = Array(data.dropFirst(bom))
    }

    public init(contentsOf url: URL) throws {
        guard url.isFileURL else { throw VariableCSVError.notAFile }
        // A URL reused after editing a CSV can still have the former size cached.
        var current = url
        current.removeAllCachedResourceValues()
        let info = try current.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true else { throw VariableCSVError.notAFile }
        guard let size = info.fileSize, size <= Self.maxBytes else { throw VariableCSVError.fileTooLarge }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        // Also cap the read if the file changed after checking its size.
        let data = try file.read(upToCount: Self.maxBytes + 1) ?? Data()
        guard data.count <= Self.maxBytes else { throw VariableCSVError.fileTooLarge }
        guard data.count == size else { throw VariableCSVError.fileChanged }
        try self.init(data: data)
    }

    public func table(delimiter: Delimiter = .automatic) throws -> VariableDataTable {
        let separator = try delimiter.byte ?? detectSeparator()
        var parser = CSVParser(bytes: bytes, separator: separator)
        return try parser.parse()
    }

    private func detectSeparator() throws -> UInt8 {
        // Only examine the first logical record. An escaped quote flips this flag twice.
        var counts: [UInt8: Int] = [:]
        var quoted = false
        for byte in bytes.drop(while: { $0 == 10 || $0 == 13 }) {
            if byte == 34 { quoted.toggle() }
            if quoted { continue }
            if byte == 10 || byte == 13 { break }
            if byte == 44 || byte == 59 || byte == 9 { counts[byte, default: 0] += 1 }
        }
        guard let highest = counts.values.max() else { return 44 } // One column.
        let winners = counts.filter { $0.value == highest }
        guard winners.count == 1, let result = winners.keys.first else { throw VariableCSVError.ambiguous }
        return result
    }
}

public enum VariableCSVError: LocalizedError, Equatable {
    case notAFile, fileTooLarge, fileChanged, invalidEncoding, ambiguous, missingHeader, missingRows
    case emptyHeader(column: Int), duplicateHeader(column: Int)
    case tooManyColumns(line: Int), tooManyRows, fieldTooLong(line: Int, column: Int)
    case wrongWidth(line: Int, expected: Int, actual: Int)
    case unexpectedQuote(line: Int, column: Int), missingQuote(line: Int, column: Int)
    case afterQuote(line: Int, column: Int)

    public var errorDescription: String? {
        switch self {
        case .notAFile: "Elegí un archivo CSV o TSV de tu Mac."
        case .fileTooLarge: "El archivo supera los 4 MiB. Dividilo en archivos más chicos."
        case .fileChanged: "El tamaño del archivo cambió durante la lectura. Volvé a elegirlo."
        case .invalidEncoding: "Guardá el archivo como texto UTF-8 sin caracteres nulos."
        case .ambiguous: "Hay más de un separador posible. Elegí el que divide las columnas."
        case .missingHeader: "El archivo está vacío. Agregá encabezados y al menos una fila de datos."
        case .missingRows: "Solo hay encabezados. Agregá al menos una fila de datos."
        case .emptyHeader(let column): "Falta el nombre de la columna \(column). Completá el encabezado."
        case .duplicateHeader(let column): "El nombre de la columna \(column) está repetido. Usá nombres únicos."
        case .tooManyColumns(let line): "La línea \(line) supera el máximo de \(VariableCSV.maxColumns) columnas."
        case .tooManyRows: "El archivo supera las \(VariableDataTable.maxRows) filas de datos. Dividilo en partes."
        case .fieldTooLong(let line, let column):
            "El valor de la línea \(line), columna \(column), supera los \(VariableCSV.maxFieldBytes) bytes."
        case .wrongWidth(let line, let expected, let actual):
            "La línea \(line) tiene \(actual == 1 ? "1 campo" : "\(actual) campos") y el encabezado tiene \(expected). Revisá el separador y las comillas."
        case .unexpectedQuote(let line, let column):
            "Hay una comilla suelta en la línea \(line), columna \(column). Encerrá el campo entre comillas y duplicá las internas."
        case .missingQuote(let line, let column):
            "Falta cerrar las comillas del campo que empieza en la línea \(line), columna \(column)."
        case .afterQuote(let line, let column):
            "Hay texto después de la comilla de cierre en la línea \(line), columna \(column). Revisá el separador."
        }
    }
}

/// ASCII punctuation cannot occur inside a multibyte UTF-8 sequence. Scanning bytes
/// also lets us preserve embedded CRLF while counting it as one physical line.
private struct CSVParser {
    let bytes: [UInt8]
    let separator: UInt8
    var index = 0
    var line = 1
    var field: [UInt8] = []

    mutating func parse() throws -> VariableDataTable {
        var columns: [String] = []
        var rows: [[String]] = []
        while index < bytes.count {
            if consumeNewline() { continue }
            let start = line
            var record: [String] = []
            repeat {
                guard record.count < VariableCSV.maxColumns else { throw VariableCSVError.tooManyColumns(line: start) }
                record.append(try readField(column: record.count + 1))
                if index == bytes.count || consumeNewline() { break }
                index += 1 // Separator. Read one more field even at EOF.
            } while true

            if columns.isEmpty {
                var seen = Set<String>()
                for (offset, header) in record.enumerated() {
                    let name = header.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { throw VariableCSVError.emptyHeader(column: offset + 1) }
                    guard seen.insert(name.lowercased()).inserted else {
                        throw VariableCSVError.duplicateHeader(column: offset + 1)
                    }
                    columns.append(name)
                }
            } else {
                guard record.count == columns.count else {
                    throw VariableCSVError.wrongWidth(line: start, expected: columns.count, actual: record.count)
                }
                guard rows.count < VariableDataTable.maxRows else { throw VariableCSVError.tooManyRows }
                rows.append(record)
            }
        }
        guard !columns.isEmpty else { throw VariableCSVError.missingHeader }
        guard !rows.isEmpty else { throw VariableCSVError.missingRows }
        return VariableDataTable(columns: columns, rows: rows)
    }

    mutating func consumeNewline() -> Bool {
        guard index < bytes.count, bytes[index] == 10 || bytes[index] == 13 else { return false }
        if bytes[index] == 13, index + 1 < bytes.count, bytes[index + 1] == 10 { index += 1 }
        index += 1
        line += 1
        return true
    }

    mutating func readField(column: Int) throws -> String {
        let start = line
        let quoted = index < bytes.count && bytes[index] == 34
        if quoted { index += 1 }
        field.removeAll(keepingCapacity: true)
        while index < bytes.count {
            let byte = bytes[index]
            if !quoted, byte == separator || byte == 10 || byte == 13 { break }
            index += 1
            if byte == 34 {
                guard quoted else { throw VariableCSVError.unexpectedQuote(line: line, column: column) }
                if index == bytes.count || bytes[index] != 34 {
                    guard index == bytes.count || [separator, 10, 13].contains(bytes[index]) else {
                        throw VariableCSVError.afterQuote(line: line, column: column)
                    }
                    return String(decoding: field, as: UTF8.self)
                }
                index += 1 // Doubled quote.
            } else if byte == 10 || (byte == 13 && (index == bytes.count || bytes[index] != 10)) {
                line += 1
            }
            guard field.count < VariableCSV.maxFieldBytes else {
                throw VariableCSVError.fieldTooLong(line: start, column: column)
            }
            field.append(byte)
        }
        guard !quoted else { throw VariableCSVError.missingQuote(line: start, column: column) }
        return String(decoding: field, as: UTF8.self)
    }
}
