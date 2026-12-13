import Foundation
import Observation

/// Serializes explicit copies. A failure, timeout or cancellation stops the whole batch.
@MainActor @Observable
public final class PrintQueue {
    public private(set) var progress = PrintProgress()
    public private(set) var result: PrintResult?
    public private(set) var busy = false
    public private(set) var copy = 0
    public private(set) var copies = 0
    public private(set) var name = ""
    public private(set) var deviceName = ""
    @ObservationIgnored private let makeSession: () -> any PrinterSession
    @ObservationIgnored private var session: (any PrinterSession)?
    @ObservationIgnored private var token: UUID?
    @ObservationIgnored private var stopRequested = false

    public init(makeSession: @escaping () -> any PrinterSession = { P11BluetoothSession() }) {
        self.makeSession = makeSession
    }

    @discardableResult
    public func print(_ job: L11Job, name: String, copies: Int = 1, settings: BLESettings,
                      onStart: @escaping (Int) -> Void = { _ in },
                      onResult: @escaping (Int, PrintResult) -> Void = { _, _ in }) -> Bool {
        guard !busy, (1...20).contains(copies), settings.isValid else { return false }
        self.copies = copies
        self.name = name
        copy = 1
        stopRequested = false
        busy = true
        run(job, settings: settings, onStart: onStart, onResult: onResult)
        return true
    }

    public func probe(settings: BLESettings) {
        guard !busy, settings.isValid else { return }
        copy = 0
        copies = 0
        name = settings.deviceName
        busy = true
        stopRequested = false
        run(nil, settings: settings, onStart: { _ in }, onResult: { _, _ in })
    }

    public func cancel() {
        stopRequested = true
        session?.cancel()
    }

    public func clearStatus() {
        guard !busy else { return }
        result = nil
        progress = PrintProgress()
        deviceName = ""
    }

    private func run(_ job: L11Job?, settings: BLESettings,
                     onStart: @escaping (Int) -> Void,
                     onResult: @escaping (Int, PrintResult) -> Void) {
        let id = UUID()
        token = id
        result = nil
        deviceName = settings.deviceName
        progress = PrintProgress(phase: .initializing, total: job?.byteCount ?? 0)
        let connection = makeSession()
        session = connection
        onStart(copy)
        connection.start(job: job, settings: settings) { [weak self] value in
            guard let self, token == id else { return }
            progress = value
        } completion: { [weak self] outcome in
            guard let self, token == id else { return }
            token = nil
            session = nil
            progress = outcome.progress
            result = outcome
            onResult(copy, outcome)
            if let job, !stopRequested, outcome.phase == .confirmed, copy < copies {
                copy += 1
                run(job, settings: settings, onStart: onStart, onResult: onResult)
            } else {
                busy = false
            }
        }
    }
}
