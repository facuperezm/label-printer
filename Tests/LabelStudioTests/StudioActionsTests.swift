import Foundation
import LabelCore
import Testing
@testable import LabelStudio

@MainActor
private final class RecordingSession: PrinterSession {
    var jobs = [L11Job]()
    var outcome: PrintPhase = .confirmed

    func start(job: L11Job?, settings: BLESettings, progress: @escaping (PrintProgress) -> Void,
               completion: @escaping (PrintResult) -> Void) {
        guard let job else { Issue.record("No se esperaba una prueba de conexión"); return }
        jobs.append(job)
        completion(PrintResult(phase: outcome, detail: outcome.title, sent: job.byteCount, total: job.byteCount))
    }

    func cancel() {}
}

@MainActor
struct StudioActionsTests {
    private let store = LibraryStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let session = RecordingSession()

    private func makeActions() -> StudioActions {
        let queue = PrintQueue { session }
        let studio = StudioSession(store: store, queue: queue)
        var draft = studio.library
        draft.selectBluetoothPrinter(.init(deviceName: "P11-DEMO"))
        studio.applyPrinters(from: draft)
        return StudioActions(studio: studio)
    }

    @Test func firstClickUsesThePreviewAndExactlyOneJob() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let actions = makeActions()
        let preview = try #require(actions.rendered)
        actions.requestPrint(preview)
        #expect(session.jobs == [L11Job(bitmap: preview.bitmap)])
        #expect(actions.pending == nil)
        let record = try #require(try store.loadHistory().first)
        #expect(record.result.phase == .confirmed)
        #expect(record.result.sent == 2769)
        #expect(record.preview == (try preview.bitmap.png()))
    }

    @Test func warningAndBatchRequireExplicitActionAndKeepASnapshot() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let actions = makeActions()
        let studio = actions.studio
        studio.add(LabelElement(.text(LabelText("Otra línea"))))
        studio.copies = 2
        let preview = try #require(actions.rendered)
        #expect(preview.overlappingText)
        actions.requestPrint(preview)
        #expect(session.jobs.isEmpty)
        let request = try #require(actions.pending)
        #expect(request.reason.contains("superpuestos"))
        #expect(request.reason.contains("2 copias"))
        studio.undo()
        actions.send(request)
        #expect(session.jobs == Array(repeating: L11Job(bitmap: preview.bitmap), count: 2))
        #expect(studio.copies == 1)
        #expect(try store.loadHistory().map(\.copy) == [2, 1])
    }

    @Test func unconfirmedJobRequiresReviewEvenAfterRestart() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        session.outcome = .unconfirmed
        let original = makeActions()
        original.requestPrint(original.rendered)
        let reopened = makeActions()
        reopened.requestPrint(reopened.rendered)
        #expect(session.jobs.count == 1)
        let warning = try #require(reopened.pending)
        #expect(warning.reason.contains("evitar duplicados"))
    }
}
