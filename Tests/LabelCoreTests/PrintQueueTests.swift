import Foundation
import Testing
@testable import LabelCore

@MainActor
private final class FakeSession: PrinterSession {
    var jobs = [L11Job]()
    var completion: ((PrintResult) -> Void)?
    func start(job: L11Job?, settings: BLESettings, progress: @escaping (PrintProgress) -> Void,
               completion: @escaping (PrintResult) -> Void) {
        if let job { jobs.append(job) }
        self.completion = completion
        progress(PrintProgress(phase: .scanning, total: job?.byteCount ?? 0))
    }
    func end(_ phase: PrintPhase) {
        completion?(PrintResult(phase: phase, detail: phase.title, sent: 2769, total: 2769))
    }
    func cancel() { end(.cancelled) }
}

@MainActor
struct PrintQueueTests {
    @Test func copiesOnlyAdvanceAfterIndependentAcknowledgments() throws {
        var sessions = [FakeSession]()
        let queue = PrintQueue {
            let session = FakeSession()
            sessions.append(session)
            return session
        }
        let job = try L11Job(bitmap: LabelRenderer.render(LabelTemplate.travel.document, roll: .init()).bitmap)
        var reported: [Int] = []
        let accepted = queue.print(job, name: "Viaje", copies: 3, settings: .init(deviceName: "P11-DEMO"),
                                   onResult: { index, _ in reported.append(index) })
        #expect(accepted && queue.busy)
        #expect(!queue.print(job, name: "Segundo", settings: .init(deviceName: "P11-DEMO")))
        queue.probe(settings: .init(deviceName: "P11-DEMO"))
        #expect(sessions.count == 1)
        sessions[0].end(.confirmed)
        #expect(sessions.count == 2 && queue.copy == 2)
        sessions[0].end(.confirmed)
        #expect(sessions.count == 2)
        sessions[1].end(.unconfirmed)
        #expect(!queue.busy)
        #expect(sessions.flatMap(\.jobs) == [job, job])
        #expect(reported == [1, 2])
        #expect(queue.progress.phase == .unconfirmed)
    }

    @Test func cancellationAndProbeNeverSubmitExtraJobs() throws {
        let session = FakeSession()
        let queue = PrintQueue { session }
        queue.probe(settings: .init(deviceName: "P11-DEMO"))
        #expect(session.jobs.isEmpty)
        session.end(.verified)
        #expect(!queue.busy)
        let job = try L11Job(bitmap: LabelRenderer.render(LabelTemplate.travel.document, roll: .init()).bitmap)
        #expect(!queue.print(job, name: "Viaje", copies: 0, settings: .init(deviceName: "P11-DEMO")))
        #expect(queue.print(job, name: "Viaje", copies: 2, settings: .init(deviceName: "P11-DEMO")))
        queue.cancel()
        session.end(.confirmed)
        #expect(queue.progress.phase == .cancelled)
        #expect(session.jobs == [job])
    }

    @Test func reopeningDuringAnUnfinishedCopyDoesNotResubmitIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LibraryStore(folder: folder)
        let device = FakeSession()
        let queue = PrintQueue { device }
        let studio = StudioSession(store: store, queue: queue)
        var draft = studio.library
        draft.selectBluetoothPrinter(.init(deviceName: "P11-DEMO"))
        studio.applyPrinters(from: draft)
        let label = try LabelRenderer.render(studio.document, roll: studio.roll)
        studio.send(label, name: "Viaje", profile: studio.printer, count: 3)
        #expect(studio.history.isEmpty)
        #expect(device.jobs.count == 1)
        device.end(.confirmed)
        #expect(studio.history.map(\.copy) == [1])
        #expect(device.jobs.count == 2)
        // A cold start reads only the checkpoint. It cannot start Bluetooth.
        let reopened = StudioSession(store: store, queue: PrintQueue { device })
        #expect(reopened.history.map(\.copy) == [2, 1])
        #expect(reopened.history.map(\.result.phase) == [.interrupted, .confirmed])
        #expect(reopened.needsPaperCheck)
        #expect(!reopened.queue.busy)
        #expect(device.jobs.count == 2)
        device.end(.unconfirmed)
        #expect(try store.loadHistory().map(\.result.phase) == [.unconfirmed, .confirmed])
        #expect(studio.needsPaperCheck)
        queue.probe(settings: .init(deviceName: "P11-DEMO"))
        device.end(.verified)
        #expect(studio.needsPaperCheck)
        #expect(device.jobs.count == 2)
    }
}
