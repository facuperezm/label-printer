import Foundation
import Observation

public enum DirectPrintPhase: Equatable, Sendable {
    case review, initializingBluetooth, searching, connecting, configuring, sending, draining
    case delivered, cancelled, timedOut(String), failed(String)

    public var busy: Bool {
        switch self {
        case .initializingBluetooth, .searching, .connecting, .configuring, .sending, .draining: true
        case .review, .delivered, .cancelled, .timedOut, .failed: false
        }
    }
}

/// Los adaptadores solo informan sobre el transporte. Ningún evento confirma que haya salido papel.
enum DirectPrintEvent {
    case searching, connecting, configuring, ready, writable, processed, failed(String)
}

@MainActor
protocol DirectPrintTransport: AnyObject {
    var maximumWrite: Int { get }
    var canWrite: Bool { get }
    func open(_ receive: @escaping @MainActor (DirectPrintEvent) -> Void)
    func write(_ bytes: Data, last: Bool)
    func close(abort: Bool)
}

/// Una sesión por revisión, con una única escritura en curso y sin reanudación.
@MainActor @Observable
public final class DirectPrintSession {
    public let job: DirectPrintJob
    public private(set) var phase = DirectPrintPhase.review
    /// Incluye el fragmento en curso, cuyo resultado puede quedar indeterminado.
    public private(set) var submitted = 0
    /// En BLE sin respuesta solo cuenta bytes entregados a Core Bluetooth.
    public private(set) var processed = 0

    @ObservationIgnored private let makeTransport: () -> any DirectPrintTransport
    @ObservationIgnored private let clock: () -> ContinuousClock.Instant
    @ObservationIgnored private var transport: (any DirectPrintTransport)?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var deadline = ContinuousClock.now
    @ObservationIgnored private var nextWrite = ContinuousClock.now

    public convenience init(job: DirectPrintJob) {
        let destination = job.destination
        self.init(job: job, makeTransport: {
            switch destination {
            case .tcp(let printer): DirectTCPTransport(printer: printer)
            case .ble(let printer): DirectBLETransport(printer: printer)
            }
        })
    }

    init(job: DirectPrintJob, makeTransport: @escaping () -> any DirectPrintTransport,
         clock: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.job = job
        self.makeTransport = makeTransport
        self.clock = clock
    }

    public func send(compatibilityChecked: Bool) {
        guard phase == .review, compatibilityChecked else { return }
        switch job.destination {
        case .ble: begin(.initializingBluetooth, limit: .seconds(60))
        case .tcp: begin(.connecting, limit: .seconds(30))
        }
        let link = makeTransport()
        transport = link
        link.open { [weak self] event in self?.receive(event) }
    }

    public func cancel() {
        guard phase.busy else { return }
        finish(.cancelled)
    }

    private var ble: DirectBLEPrinter? {
        if case .ble(let printer) = job.destination { return printer }
        return nil
    }

    private func begin(_ phase: DirectPrintPhase, limit: Duration = .seconds(15)) {
        self.phase = phase
        deadline = clock() + limit
        wake(at: deadline)
    }

    private func receive(_ event: DirectPrintEvent) {
        guard phase.busy, !expired() else { return }
        switch event {
        case .searching where phase == .initializingBluetooth:
            begin(.searching)
        case .connecting where phase == .searching:
            begin(.connecting)
        case .configuring where phase == .connecting && ble != nil:
            begin(.configuring)
        case .ready where phase == (ble == nil ? .connecting : .configuring):
            phase = .sending
            nextWrite = clock()
            deadline = nextWrite + .seconds(15)
            advance()
        case .writable where ble?.writeType == .withoutResponse:
            advance()
        case .processed where phase == .sending && submitted > processed:
            processed = submitted
            let now = clock()
            if processed == job.byteCount {
                guard ble?.writeType == .withoutResponse else { finish(.delivered); return }
                // Dejar vaciar la cola local antes de soltar el enlace. No implica recepción.
                phase = .draining
                nextWrite = now + .milliseconds(max(500, ble?.delayMS ?? 0))
            } else {
                nextWrite = now + .milliseconds(ble?.delayMS ?? 0)
            }
            deadline = now + .seconds(15)
            // Una escritura BLE sin respuesta informa el progreso en la misma llamada.
            // Incluso con la pausa mínima, devolver el control antes del próximo fragmento.
            if ble != nil { wake(at: nextWrite) } else { advance() }
        case .failed(let message):
            finish(.failed(message))
        default:
            break
        }
    }

    /// También se ejecuta al vencer el temporizador. Un aviso de espacio nunca adelanta
    /// la próxima escritura ni extiende el plazo de una transferencia bloqueada.
    func advance() {
        guard phase.busy, !expired(), let transport else { return }
        guard phase == .sending || phase == .draining, processed == submitted else {
            wake(at: deadline)
            return
        }
        if clock() < nextWrite { wake(at: nextWrite); return }
        guard transport.canWrite else { wake(at: deadline); return }
        if phase == .draining { finish(.delivered); return }
        let maximum = min(transport.maximumWrite, ble?.chunkSize ?? 16_384)
        guard maximum > 0 else {
            finish(.failed("El transporte no admite una escritura de tamaño válido."))
            return
        }
        let start = submitted
        submitted = min(start + maximum, job.byteCount)
        deadline = clock() + .seconds(15)
        wake(at: deadline)
        transport.write(job.bytes.subdata(in: start..<submitted), last: submitted == job.byteCount)
    }

    private func wake(at instant: ContinuousClock.Instant) {
        timer?.cancel()
        timer = Task { @MainActor [weak self] in
            do { try await Task.sleep(until: instant, clock: .continuous) } catch { return }
            guard !Task.isCancelled else { return }
            self?.advance()
        }
    }

    private func expired() -> Bool {
        guard clock() >= deadline else { return false }
        let reason = switch phase {
        case .initializingBluetooth: "Bluetooth no respondió en 60 s. Revisá el permiso en Ajustes del Sistema."
        case .searching: "No se encontró un anuncio único con ese nombre y servicio en 15 s."
        case .connecting: ble == nil
            ? "La conexión TCP no se completó en 30 s. Revisá el permiso de red local, la dirección y el puerto."
            : "La impresora no se conectó por Bluetooth en 15 s."
        case .configuring: "La consulta del servicio y la característica superó los 15 s."
        default: "El transporte pasó 15 s sin completar la escritura o liberar el búfer."
        }
        finish(.timedOut(reason))
        return true
    }

    private func finish(_ result: DirectPrintPhase) {
        // Marcar el resultado antes de cancelar para ignorar notificaciones tardías o sincrónicas.
        phase = result
        timer?.cancel()
        timer = nil
        transport?.close(abort: result != .delivered)
        transport = nil
    }
}
