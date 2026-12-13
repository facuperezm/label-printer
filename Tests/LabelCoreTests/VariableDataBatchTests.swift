import Foundation
import LabelCore
import Testing

struct VariableDataBatchTests {
    @Test func numberPaddingIsAMinimumAndHandlesZeroAndMaximum() throws {
        let table = try VariableDataTable(start: 98, count: 4, prefix: "Ñ-", minimumDigits: 2)
        #expect(table.columns == [VariableDataTable.numberColumn])
        #expect(try table.values(at: 0) == ["Ñ-98"])
        #expect(try table.values(at: 3) == ["Ñ-101"])
        let zeros = try VariableDataTable(start: 0, count: 12, prefix: "L-", minimumDigits: 4)
        #expect(try zeros.values(at: 0) == ["L-0000"])
        #expect(try zeros.values(at: 11) == ["L-0011"])
        let maximum = try VariableDataTable(start: .max - 1, count: 2)
        #expect(try maximum.values(at: 1) == [String(Int.max)])
        #expect(throws: VariableDataError.invalidRow) { try maximum.values(at: -1) }
        #expect(throws: VariableDataError.invalidRow) { try maximum.values(at: 2) }
    }

    @Test func rejectsInvalidSeriesBeforeGeneratingRows() {
        #expect(throws: VariableDataError.invalidCount) { try VariableDataTable(start: 1, count: 0) }
        #expect(throws: VariableDataError.invalidCount) { try VariableDataTable(start: 1, count: .max) }
        #expect(throws: VariableDataError.invalidStart) { try VariableDataTable(start: -1, count: 1) }
        #expect(throws: VariableDataError.numberOverflow) { try VariableDataTable(start: .max, count: 2) }
        #expect(throws: VariableDataError.invalidDigits) {
            try VariableDataTable(start: 1, count: 1, minimumDigits: .max)
        }
        #expect(throws: VariableDataError.prefixTooLong) {
            try VariableDataTable(start: 1, count: 1, prefix: String(repeating: "🍐", count: 33))
        }
    }

    @Test func changesOnlyAssignedValuesAndNeverMutatesTheSource() throws {
        var style = LabelText("Igual", size: 18, weight: .bold, spacing: 0.7, family: .serif)
        style.alignment = .right
        let a = LabelElement(.text(style), x: 162, y: 22)
        let b = LabelElement(.text(style), x: 160, y: 45)
        let c = LabelElement(.text(LabelText("Copiar")), x: 68, y: 69)
        let fixed = LabelElement(.text(LabelText("Fijo")))
        let original = LabelDocument(name: "Prueba", elements: [
            a, b, c, fixed, LabelElement(.line), LabelElement(.image(Data([1, 2, 3])))
        ])
        let csv = try VariableCSV(data: Data("Nombre;SKU\n\"Pino\r\nazul\";002\nCedro;".utf8)).table()
        let batch = try VariableBatch(document: original, roll: RollProfile(), data: csv,
                                      assignments: [a.id: "Nombre", b.id: "SKU", c.id: "SKU"])
        let first = try batch.document(at: 0)
        var expected = original
        style.value = "Pino azul"
        expected.elements[0].content = .text(style)
        style.value = "002"
        expected.elements[1].content = .text(style)
        expected.elements[2].content = .text(LabelText("002"))
        #expect(first == expected)
        let second = try batch.document(at: 1)
        #expect(second.elements[2].content == .text(LabelText("")))
        #expect(try batch.document(at: 0) == first)
        #expect(try csv.values(at: 0) == ["Pino\r\nazul", "002"])
        #expect(original.elements.prefix(3) == [a, b, c])
        #expect(throws: VariableDataError.invalidRow) { try batch.document(at: 2) }
    }

    @Test func validatesAssignmentsAndRejectsAmbiguousElementIDs() throws {
        let a = LabelElement(.text(LabelText("A")))
        let b = LabelElement(.line)
        let data = try VariableDataTable(start: 8, count: 2)
        let column = VariableDataTable.numberColumn
        func make(_ assignments: [UUID: String], _ elements: [LabelElement]) throws -> VariableBatch {
            try VariableBatch(document: LabelDocument(name: "Prueba", elements: elements),
                              roll: RollProfile(), data: data, assignments: assignments)
        }
        #expect(throws: VariableDataError.noAssignments) { try make([:], [a, b]) }
        #expect(throws: VariableDataError.invalidTarget) { try make([b.id: column], [a, b]) }
        #expect(throws: VariableDataError.invalidTarget) { try make([UUID(): column], [a]) }
        #expect(throws: VariableDataError.invalidTarget) { try make([a.id: column], [a, a]) }
        #expect(throws: VariableDataError.invalidColumn) { try make([a.id: "Otra"], [a]) }
    }

    @Test func limitsWorkOnLargeCanvasesWithoutCreatingBitmaps() throws {
        let text = LabelElement(.text(LabelText("Código")))
        var roll = RollProfile()
        roll.size = try #require(CanvasSize(width: 2048, height: 2048))
        let maximum = VariableBatch.pixelBudget / roll.size.pixelCount
        func make(count: Int) throws -> VariableBatch {
            try VariableBatch(document: LabelDocument(name: "Grande", elements: [text]), roll: roll,
                              data: VariableDataTable(start: 1, count: count),
                              assignments: [text.id: VariableDataTable.numberColumn])
        }
        #expect(try make(count: maximum).data.rowCount == maximum)
        #expect(throws: VariableDataError.tooManyPixels(maxRows: maximum)) { try make(count: maximum + 1) }
    }
}
