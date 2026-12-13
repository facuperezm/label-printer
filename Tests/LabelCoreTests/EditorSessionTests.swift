import Foundation
import Testing
@testable import LabelCore

@MainActor
struct EditorSessionTests {
    private let store = LibraryStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))

    @Test func reorderingUsesPainterOrderAndRetainsSelection() throws {
        let studio = StudioSession(store: store)
        defer { studio.save(); try? FileManager.default.removeItem(at: store.folder) }
        studio.select(.template(.travel))
        let original = studio.document
        let element = try #require(original.elements.first)
        studio.selectedID = element.id
        #expect(!studio.canReorderSelected(.backward))
        studio.reorderSelected(.back)
        #expect(studio.isTemplate && !studio.canUndo && studio.library.designs.isEmpty)
        studio.reorderSelected(.forward)
        #expect(studio.document.elements[1] == element)
        #expect(!studio.isTemplate && studio.library.designs.count == 1)
        #expect(studio.templates[.travel] == original)
        studio.reorderSelected(.front)
        #expect(studio.document.elements.last == element)
        #expect(!studio.canReorderSelected(.front))
        studio.reorderSelected(.forward)
        studio.undo()
        #expect(studio.document.elements[1] == element)
        studio.redo()
        studio.reorderSelected(.backward)
        #expect(studio.document.elements.dropLast().last == element)
        studio.reorderSelected(.back)
        #expect(studio.document.elements == original.elements)
        #expect(studio.selectedID == element.id)
    }

    @Test func positioningPreviewIsPureAndAReleaseIsOneUndo() throws {
        let studio = StudioSession(store: store)
        defer { studio.save(); try? FileManager.default.removeItem(at: store.folder) }
        studio.select(.template(.travel))
        let doc = studio.document
        let element = try #require(doc.elements.last)
        studio.selectedID = element.id
        let output = try LabelRenderer.render(doc, roll: studio.roll)
        let projection = EditorTransform(element: element, roll: studio.roll, bounds: output.bounds)
        let samples = (1...100).map { index in
            projection.move(by: CGSize(width: -index, height: -index / 2), tolerance: 2)
        }
        #expect(!studio.canUndo && studio.library.designs.isEmpty && studio.document == doc)
        let released = try #require(samples.last?.element)
        studio.update(released)
        #expect(studio.selected == released)
        #expect(studio.library.designs.count == 1)
        studio.undo()
        #expect(!studio.canUndo && studio.canRedo)
        #expect(studio.document.elements == doc.elements && studio.selected == element)
        studio.redo()
        #expect(studio.selected == released)
        studio.alignSelected(.verticalCenter)
        #expect(studio.selected?.y == 48)
        studio.undo()
        #expect(studio.selected == released)
    }

    @Test func readOnlySessionDoesNotCreateAnEditableCopy() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        try store.saveLibrary(StudioLibrary())
        try Data("incompleta".utf8).write(to: store.folder.appendingPathComponent("library.json"))
        let studio = StudioSession(store: store)
        let before = studio.document
        studio.selectedID = before.elements.first?.id
        #expect(!studio.canEdit && !studio.canReorderSelected(.front))
        studio.alignSelected(.bottom)
        studio.reorderSelected(.front)
        #expect(studio.document == before && !studio.canUndo && studio.library.designs.isEmpty)
    }
}
