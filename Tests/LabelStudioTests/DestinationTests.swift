import Foundation
import LabelCore
import Testing
@testable import LabelStudio

@MainActor
private final class DeviceSpy: PrinterSession {
    var jobs = 0
    func start(job: L11Job?, settings: BLESettings, progress: @escaping (PrintProgress) -> Void,
               completion: @escaping (PrintResult) -> Void) {
        jobs += 1
        completion(PrintResult(phase: .confirmed, detail: "AA", sent: job?.byteCount ?? 0, total: job?.byteCount ?? 0))
    }
    func cancel() {}
}

@MainActor
struct DestinationTests {
    private let store = LibraryStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))

    @Test func firstLaunchOpensTheMacPanelWithoutStartingBluetooth() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let spy = DeviceSpy()
        let studio = StudioSession(store: store, queue: PrintQueue { spy })
        let actions = StudioActions(studio: studio)
        #expect(studio.printer.isSystem)
        let initial = try #require(actions.rendered)
        actions.requestPrint(initial)
        #expect(actions.sheet == .systemPrint && spy.jobs == 0)
        #expect(actions.snapshot?.label.bitmap == initial.bitmap)
        actions.requestPrint(initial)
        #expect(studio.history.isEmpty && spy.jobs == 0)
    }

    @Test func customCanvasIsNeverSentToTheBluetoothSession() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let spy = DeviceSpy()
        let studio = StudioSession(store: store, queue: PrintQueue { spy })
        var profile = PrinterProfile(ble: .init(deviceName: "P11-DEMO"))
        profile.roll.size = try #require(CanvasSize(width: 600, height: 180))
        let output = try LabelRenderer.render(studio.document, roll: profile.roll)
        studio.send(output, name: "Prueba", profile: profile, count: 1)
        #expect(spy.jobs == 0 && studio.history.isEmpty && studio.message != nil)
    }

    @Test func historyCanOmitImagesAndBeClearedIndependently() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let spy = DeviceSpy()
        let studio = StudioSession(store: store, queue: PrintQueue { spy })
        var draft = studio.library
        draft.selectBluetoothPrinter(.init(deviceName: "P11-DEMO"))
        studio.applyPrinters(from: draft)
        studio.setPreviewStorage(false)
        let actions = StudioActions(studio: studio)
        actions.requestPrint(actions.rendered)
        #expect(spy.jobs == 1)
        let record = try #require(try store.loadHistory().first)
        #expect(record.preview == nil)
        let original = studio.library
        studio.clearHistory()
        #expect(try store.loadHistory().isEmpty)
        #expect(try store.loadLibrary() == original)
    }
}
