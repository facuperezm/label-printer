import Foundation
import Testing
@testable import LabelCore

struct LibraryTests {
    private let store = LibraryStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))

    @Test func designsAndRollsRoundTrip() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        var library = try store.loadLibrary()
        let start = library.printer
        let travel = LabelTemplate.travel.document
        library.save(travel)
        let copy = travel.duplicate(named: library.uniqueName("Viaje"))
        #expect(copy.name == "Viaje 2")
        #expect(copy.id != travel.id)
        library.save(copy)
        library.printer.roll = RollProfile(name: "Rollo 2")
        library.printer.roll.offsetX = -7
        library.printer.roll.measuredWidthMM = 29.5
        library.printer.ble.chunkLimit = 40
        #expect(library.printer.rolls.first == start.roll)
        var other = PrinterProfile()
        other.ble.deviceName = "P11-OTRA"
        library.printer = other
        #expect(library.printer.roll.offsetX == 4)
        library.activePrinterID = start.id
        #expect(library.printer.roll.offsetX == -7)
        try store.saveLibrary(library)
        let restored = try store.loadLibrary()
        #expect(restored == library)
        #expect(restored.designs.first == copy)
        library.remove(copy.id)
        #expect(library.selection == .template(.travel))
        #expect(library.designs == [travel])
    }

    @Test func invalidSettingsAndBrokenFilesAreNotSilentlyReplaced() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let original = StudioLibrary()
        try store.saveLibrary(original)
        var broken = original
        broken.printer.ble.chunkLimit = 0
        #expect(throws: LibraryError.self) { try store.saveLibrary(broken) }
        #expect(try store.loadLibrary() == original)
        let file = store.folder.appendingPathComponent("library.json")
        let data = Data("{".utf8)
        try data.write(to: file)
        #expect(throws: LibraryError.self) { try store.loadLibrary() }
        #expect(try Data(contentsOf: file) == data)
    }

    @Test func historyKeepsBothNotificationChannelsAndBitmap() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let result = PrintResult(phase: .confirmed, detail: "AA", sent: 2769, total: 2769,
                                 notifications: [.init(channel: .control, data: Data([1, 4])),
                                                 .init(channel: .rx, data: Data([0xAA]))])
        let bitmap = try LabelRenderer.render(LabelTemplate.travel.document, roll: RollProfile()).bitmap
        let entry = PrintRecord(name: "Viaje", printer: "P11-DEMO", roll: "Precortado",
                                copy: 1, copies: 1, preview: try bitmap.png(), result: result)
        try store.saveHistory([entry])
        try store.saveLibrary(StudioLibrary())
        #expect(try store.loadHistory() == [entry])
    }
}
