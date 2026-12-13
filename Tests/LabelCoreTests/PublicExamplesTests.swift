import Foundation
import Testing
@testable import LabelCore

struct PublicExamplesTests {
    private let examples = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("designs", isDirectory: true)

    @Test func shippedDesignMatchesTemplateWithBothPrintProfiles() throws {
        let file = try LabelFile.read(from: examples.appendingPathComponent("Orbita.labelstudio"))
        #expect(file.canvas == .standard)
        #expect(file.document.elements.count == 5)
        let editable = file.document.elements.allSatisfy(\.isEditable)
        #expect(editable)
        for roll in [PrinterProfile.system.roll, RollProfile()] {
            let fileOutput = try LabelRenderer.render(file.document, roll: roll)
            let template = try LabelRenderer.render(LabelTemplate.orbit.document, roll: roll)
            #expect(fileOutput.warning == nil)
            #expect(fileOutput.bitmap == template.bitmap)
            #expect(L11Job(bitmap: fileOutput.bitmap).byteCount == 2769)
        }
    }

    @Test func inventoryCSVProducesThreeCleanLabels() throws {
        let table = try VariableCSV(contentsOf: examples.appendingPathComponent("Inventario.csv")).table()
        let design = LabelTemplate.inventory.document
        let ids = design.elements.filter {
            if case .text = $0.content { return true }
            return false
        }.map(\.id)
        #expect(table.columns == ["Numero", "Seccion", "Articulo", "Detalle"])
        #expect(table.rowCount == 3 && ids.count == table.columns.count)
        let assignments = Dictionary(uniqueKeysWithValues: zip(ids, table.columns))
        for roll in [PrinterProfile.system.roll, RollProfile()] {
            let batch = try VariableBatch(document: design, roll: roll, data: table, assignments: assignments)
            let problems = try batch.review()
            #expect(problems.isEmpty)
            for (row, expected) in ["07", "08", "09"].enumerated() {
                let page = try batch.preview(at: row)
                #expect(page.document.elements.first?.title == expected)
                #expect(!page.label.bitmap.isBlank)
            }
        }
    }
}
