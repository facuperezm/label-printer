import Foundation
import Testing
@testable import LabelCore

struct LayerStateTests {
    @Test func hiddenLayersNeverReachPixelsWarningsOrPrinter() throws {
        let roll = RollProfile()
        let title = LabelElement(.text(LabelText("Prueba")))
        var line = LabelElement(.line, width: 390, height: 9)
        let baseline = try LabelRenderer.render(LabelDocument(name: "Control", elements: [title]), roll: roll)
        var document = LabelDocument(name: "Demo", elements: [title, line])
        let visible = try LabelRenderer.render(document, roll: roll)
        #expect(visible.touchesRule && visible.clipped.contains(line.id))
        #expect(visible.bitmap != baseline.bitmap)
        line.isHidden = true
        document.elements[1] = line
        let hidden = try LabelRenderer.render(document, roll: roll)
        #expect(hidden.bounds == baseline.bounds)
        #expect(!hidden.touchesRule && hidden.clipped.isEmpty && hidden.warning == nil)
        #expect(hidden.bitmap == baseline.bitmap)
        #expect(L11Job(bitmap: hidden.bitmap) == L11Job(bitmap: baseline.bitmap))
        document.elements[0].isHidden = true
        let empty = try LabelRenderer.render(document, roll: roll)
        #expect(empty.bitmap.isBlank && empty.bounds.isEmpty)
    }

    @Test func oldDesignsDefaultToEditableAndFlagsRoundTrip() throws {
        let original = LabelElement(.text(LabelText("0007")))
        let before = try JSONEncoder().encode(original)
        let text = String(decoding: before, as: UTF8.self)
        #expect(!text.contains("hidden") && !text.contains("locked"))
        var element = try JSONDecoder().decode(LabelElement.self, from: before)
        #expect(element.isEditable)
        element.isHidden = true
        element.isLocked = true
        let doc = LabelDocument(name: "Borrador", elements: [element])
        let file = try LabelFile(document: doc, canvas: .standard)
        let restored = try LabelFile.decode(file.data())
        #expect(restored.document == doc)
        #expect(restored.document.elements[0].isHidden && restored.document.elements[0].isLocked)
        element.isHidden = false
        element.isLocked = false
        #expect(element == original)
    }

    @Test func variableDataPreservesLockedTextAndCannotTargetProtectedLayers() throws {
        let editable = LabelElement(.text(LabelText("00")), y: 23)
        var fixed = LabelElement(.text(LabelText("LOTE")), y: 66)
        fixed.isLocked = true
        var unused = LabelElement(.text(LabelText("Borrador")))
        unused.isHidden = true
        let doc = LabelDocument(name: "Demo", elements: [editable, fixed, unused])
        let series = try VariableDataTable(start: 7, count: 2, minimumDigits: 2)
        for id in [fixed.id, unused.id] {
            #expect(throws: VariableDataError.invalidTarget) {
                try VariableBatch(document: doc, roll: .init(), data: series,
                                  assignments: [id: VariableDataTable.numberColumn])
            }
        }
        let batch = try VariableBatch(document: doc, roll: .init(), data: series,
                                      assignments: [editable.id: VariableDataTable.numberColumn])
        let preview = try batch.preview(at: 1)
        #expect(preview.document.elements[0].title == "08")
        #expect(preview.document.elements[1] == fixed && preview.label.bounds[fixed.id] != nil)
        #expect(preview.label.bounds[unused.id] == nil)
        #expect(preview.warnings.isEmpty)
    }

    @Test @MainActor func protectedLayersResistStaleEditsAndSupportUndoAndPersistence() throws {
        let store = LibraryStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let studio = StudioSession(store: store)
        defer { studio.save(); try? FileManager.default.removeItem(at: store.folder) }
        let source = try #require(studio.document.elements.first)
        studio.selectedID = source.id
        #expect(studio.canEditSelected)
        var drag = source
        drag.x += 25
        studio.toggleLock(source.id)
        #expect(!studio.canEditSelected && !studio.isTemplate)
        let locked = studio.document
        #expect(studio.selected?.isLocked == true)
        studio.update(drag)
        studio.deleteSelected()
        studio.reorderSelected(.front)
        studio.alignSelected(.right)
        #expect(studio.document == locked)
        #expect(!studio.canReorderSelected(.front))
        studio.toggleVisibility(source.id)
        #expect(studio.selected?.isHidden == true)
        studio.save()
        #expect(try store.loadLibrary() == studio.library)
        studio.undo()
        #expect(studio.document == locked)
        studio.undo()
        #expect(studio.canEditSelected && studio.selected == source)
        studio.redo()
        studio.redo()
        studio.duplicateElement()
        #expect(studio.canEditSelected && studio.selectedID != source.id)
        #expect(studio.document.elements.first?.isHidden == true)
        #expect(studio.document.elements.first?.isLocked == true)
    }
}
