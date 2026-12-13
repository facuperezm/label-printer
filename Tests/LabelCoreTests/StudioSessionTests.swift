import Foundation
import Testing
@testable import LabelCore

@MainActor
struct StudioSessionTests {
    private let store = LibraryStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))

    @Test func templateIsImmutableAndUndoKeepsTheCopy() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let studio = StudioSession(store: store)
        studio.select(.template(.travel))
        let original = studio.document
        var title = try #require(original.elements.first)
        studio.selectedID = title.id
        studio.update(title, group: "drag")
        #expect(studio.library.designs.isEmpty)
        title.y -= 1
        studio.update(title, group: "drag")
        title.y -= 3
        title.x -= 14
        studio.update(title, group: "drag")
        #expect(!studio.isTemplate && studio.library.designs.count == 1)
        #expect(studio.document.id != original.id)
        #expect(studio.selected?.x == 100 && studio.selected?.y == 18)
        #expect(studio.templates[.travel] == original)
        studio.undo()
        #expect(studio.document.elements == original.elements)
        #expect(!studio.isTemplate && !studio.canUndo)
        studio.redo()
        #expect(studio.selected == title)
        studio.rename("Shampoo")
        studio.save()
        let reloaded = StudioSession(store: store)
        #expect(reloaded.document == studio.document)
        #expect(!reloaded.needsSave)
        #expect(reloaded.document.name == "Shampoo")
        reloaded.select(.template(.travel))
        #expect(reloaded.document.elements.first?.y == 22)
        reloaded.save()
    }

    @Test func duplicateAndDeleteElementsDoNotMutateOriginals() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let studio = StudioSession(store: store)
        studio.create()
        let initial = studio.document
        studio.duplicateElement()
        #expect(studio.document.elements.count == 2)
        #expect(studio.selected?.id != initial.elements[0].id)
        studio.deleteSelected()
        #expect(studio.document == initial)
        studio.add(LabelElement(.line))
        studio.duplicate(studio.document)
        #expect(studio.library.designs.count == 2 && !studio.canUndo)
        let duplicate = studio.document.id
        studio.delete(duplicate)
        #expect(studio.isTemplate && studio.library.designs.count == 1)
        #expect(try store.loadLibrary() == studio.library)
    }

    @Test func rollCalibrationCorrectionAddsToExistingOffsets() {
        let initial = RollProfile()
        let corrected = initial.adjusted(left: 1.0, right: 2.0, top: 1.5, bottom: 0.5)
        #expect(corrected.offsetX == 8)
        #expect(corrected.offsetY == -1)
        #expect(initial.adjusted(left: 0, right: 0, top: 1, bottom: 1) == initial)
        #expect(initial.adjusted(left: -.infinity, right: 1, top: 1, bottom: 1) == initial)
    }

    @Test func malformedLibraryRemainsUntouched() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        try store.saveLibrary(StudioLibrary())
        let path = store.folder.appendingPathComponent("library.json")
        let raw = Data("broken".utf8)
        try raw.write(to: path)
        let studio = StudioSession(store: store)
        #expect(!studio.canEdit)
        #expect(studio.storageIssue != nil)
        studio.create()
        studio.rename("Nuevo")
        studio.save()
        #expect(try Data(contentsOf: path) == raw)
    }
}
