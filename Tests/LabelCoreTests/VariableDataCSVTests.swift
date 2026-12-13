import Foundation
import LabelCore
import Testing

struct VariableDataCSVTests {
    private func csv(_ string: String, delimiter: VariableCSV.Delimiter = .automatic) throws -> VariableDataTable {
        try VariableCSV(data: Data(string.utf8)).table(delimiter: delimiter)
    }

    @Test func byteOrderMarkEscapesAndEmbeddedLineBreaks() throws {
        let input = "\u{FEFF}\r\n Nombre ,\"Precio, ARS\",Código\r\n"
            + "\"Árbol, \"\"sur\"\"\",\"12,50\",0007\r\n"
            + "\"Dos\r\nlíneas\",  09  ,🪴\r\n\r\n"
        let table = try csv(input)
        #expect(table.columns == ["Nombre", "Precio, ARS", "Código"])
        #expect(table.rowCount == 2)
        #expect(try table.values(at: 0) == ["Árbol, \"sur\"", "12,50", "0007"])
        #expect(try table.values(at: 1) == ["Dos\r\nlíneas", "  09  ", "🪴"])
    }

    @Test func automaticAndExplicitSeparators() throws {
        let choices: [(String, VariableCSV.Delimiter)] = [(",", .comma), (";", .semicolon), ("\t", .tab)]
        for (separator, choice) in choices {
            let input = "\"a,b;c\td\"\(separator)b\r1\(separator)\"2\(separator)3\"\n4\(separator)5"
            let table = try csv(input)
            #expect(table == (try csv(input, delimiter: choice)))
            #expect(table.columns == ["a,b;c\td", "b"])
            #expect(try table.values(at: 0) == ["1", "2\(separator)3"])
            #expect(try table.values(at: 1) == ["4", "5"])
        }
    }

    @Test func explicitChoiceResolvesAmbiguityWithoutRereading() throws {
        let file = try VariableCSV(data: Data("Producto;Precio, ARS\nA;12,50".utf8))
        #expect(throws: VariableCSVError.ambiguous) { try file.table() }
        let table = try file.table(delimiter: .semicolon)
        #expect(try table.values(at: 0) == ["A", "12,50"])
        #expect(try file.table(delimiter: .comma).values(at: 0) == ["A;12", "50"])
    }

    @Test func combinationsOfEscapesAndSeparatorsRoundTripVerbatim() throws {
        let samples = ["", "00", " á ", "🌱", "e\u{301}", "\"", "\"\"", ",", ";", "\t", "\r\n", "\n", "\r"]
        func quote(_ value: String) -> String {
            "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        let rows = samples.flatMap { a in samples.map { b in [a + b, b + a, a + "ñ" + b] } }
        for separator in [",", ";", "\t"] {
            let heading = ["A", "B", "C"].joined(separator: separator)
            let records = rows.map { $0.map(quote).joined(separator: separator) }
            let table = try csv(([heading] + records).joined(separator: "\r\n"))
            #expect(table.rowCount == rows.count)
            for (index, row) in rows.enumerated() {
                #expect(try table.values(at: index) == row)
            }
        }
    }

    @Test func preservesEmptyCellsButSkipsEmptyPhysicalLines() throws {
        let table = try csv("\nA;B;C\r\n;;\r\n\r\n\"\";dos;\n;último;")
        #expect(table.rowCount == 3)
        #expect(try table.values(at: 0) == ["", "", ""])
        #expect(try table.values(at: 1) == ["", "dos", ""])
        #expect(try table.values(at: 2) == ["", "último", ""])
        let one = try csv("Dato\n\"\"\n\"\"\"\"\n\n007")
        #expect(one.rowCount == 3)
        #expect(try one.values(at: 0) == [""])
        #expect(try one.values(at: 1) == ["\""])
        #expect(try one.values(at: 2) == ["007"])
    }

    @Test func syntaxErrorsIncludeThePhysicalLineAndField() {
        let invalid: [(String, VariableCSVError)] = [
            ("", .missingHeader),
            ("\u{FEFF}\r\n\n", .missingHeader),
            ("A,B\n\n", .missingRows),
            ("a,  ,c\n1,2,3", .emptyHeader(column: 2)),
            ("a, Á ,á\n1,2,3", .duplicateHeader(column: 3)),
            ("A,B\n1", .wrongWidth(line: 2, expected: 2, actual: 1)),
            ("A,B\r\n\"1\r\n2\",3\r\n\n4,5,6", .wrongWidth(line: 5, expected: 2, actual: 3)),
            ("A,B\r\n1,mal\"a", .unexpectedQuote(line: 2, column: 2)),
            ("A,B\n1,\"sin\r\nfin", .missingQuote(line: 2, column: 2)),
            ("A,B\n\"dos\nlíneas\"x,1", .afterQuote(line: 3, column: 1)),
            ("A,B\n1,\"x\"\"", .missingQuote(line: 2, column: 2))
        ]
        for (input, error) in invalid {
            #expect(throws: error) { try csv(input) }
            #expect(!error.localizedDescription.isEmpty)
        }
    }

    @Test func rejectsMalformedBytesAndOversizeInput() {
        for bytes: [UInt8] in [[0xC0, 0x80], [65, 10, 0xFF], [65, 0, 10, 0], [65, 10, 0xE2, 0x82]] {
            #expect(throws: VariableCSVError.invalidEncoding) { try VariableCSV(data: Data(bytes)) }
        }
        #expect(throws: VariableCSVError.fileTooLarge) {
            try VariableCSV(data: Data(repeating: 65, count: VariableCSV.maxBytes + 1))
        }
        #expect(throws: VariableCSVError.tooManyColumns(line: 1)) {
            try csv(String(repeating: "x,", count: VariableCSV.maxColumns) + "end\n")
        }
        #expect(throws: VariableCSVError.fieldTooLong(line: 2, column: 1)) {
            try csv("A\n\"" + String(repeating: "á", count: VariableCSV.maxFieldBytes / 2 + 1) + "\"")
        }
    }

    @Test func boundsAreInclusiveAndASingleExtraRowFails() throws {
        let header = (1...VariableCSV.maxColumns).map(String.init).joined(separator: ",")
        let row = String(repeating: "0,", count: VariableCSV.maxColumns - 1)
            + String(repeating: "á", count: VariableCSV.maxFieldBytes / 2)
        #expect(try csv(header + "\n" + row).columns.count == VariableCSV.maxColumns)
        let input = "A\n" + String(repeating: "7\n", count: VariableDataTable.maxRows)
        #expect(try csv(input).rowCount == VariableDataTable.maxRows)
        #expect(throws: VariableCSVError.tooManyRows) { try csv(input + "8") }
    }

    @Test func readsOnlyRegularFilesAndChecksSizeBeforeParsing() throws {
        let folder = FileManager.default.temporaryDirectory
        let url = folder.appendingPathComponent(UUID().uuidString + ".csv")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("Código\n001".utf8).write(to: url)
        #expect(try VariableCSV(contentsOf: url).table().values(at: 0) == ["001"])
        try Data("Código\n001\n002".utf8).write(to: url)
        #expect(try VariableCSV(contentsOf: url).table().rowCount == 2)
        try Data(repeating: 65, count: VariableCSV.maxBytes + 1).write(to: url)
        #expect(throws: VariableCSVError.fileTooLarge) { try VariableCSV(contentsOf: url) }
        try Data("Código\n3".utf8).write(to: url)
        #expect(try VariableCSV(contentsOf: url).table().values(at: 0) == ["3"])
        #expect(throws: VariableCSVError.notAFile) { try VariableCSV(contentsOf: folder) }
    }
}
