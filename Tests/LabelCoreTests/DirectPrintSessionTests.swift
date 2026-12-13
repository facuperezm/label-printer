import Foundation
import Testing
@testable import LabelCore

/// Sin CBPeripheral, NWConnection, lecturas de interfaces ni esperas reales.
@MainActor private final class DirectPrintDouble: DirectPrintTransport {
    var now = ContinuousClock.now
    var maximumWrite = 64
    var canWrite = true
    var immediate = false
    var created = 0
    var opened = 0
    var closed: [Bool] = []
    var chunks: [Data] = []
    var lastFlags: [Bool] = []
    var receive: (@MainActor (DirectPrintEvent) -> Void)?

    func makeSession(ble: DirectBLEPrinter? = nil, format: ThermalFormat = .zpl) throws -> DirectPrintSession {
        let size = try #require(CanvasSize(width: 32, height: 32))
        let bitmap = try MonochromeBitmap(gray: (0..<size.pixelCount).map { UInt8(truncatingIfNeeded: $0) }, size: size)
        let target: DirectPrintDestination = if let ble { .ble(ble) } else { .tcp(try directTestTCP()) }
        let job = try DirectPrintJob(label: DirectPrintLabel(bitmap: bitmap), format: format, destination: target)
        immediate = ble?.writeType == .withoutResponse
        return DirectPrintSession(job: job, makeTransport: { self.created += 1; return self }, clock: { self.now })
    }

    func open(_ receive: @escaping @MainActor (DirectPrintEvent) -> Void) {
        opened += 1
        self.receive = receive
    }

    func write(_ bytes: Data, last: Bool) {
        chunks.append(bytes)
        lastFlags.append(last)
        if immediate { receive?(.processed) }
    }

    func close(abort: Bool) {
        closed.append(abort)
        // Un cierre puede generar eventos tardíos. Dejamos el callback activo a propósito.
        receive?(.failed("Desconexión al cerrar"))
    }

    func readyBLE() {
        for event in [DirectPrintEvent.searching, .connecting, .configuring, .ready] { receive?(event) }
    }
}

@MainActor
struct DirectPrintSessionTests {
    @Test func reviewAndSingleExplicitSendOnly() throws {
        let link = DirectPrintDouble()
        let session = try link.makeSession()
        session.cancel()
        session.send(compatibilityChecked: false)
        #expect(session.phase == .review)
        #expect(!session.phase.busy)
        #expect(link.created == 0 && link.opened == 0)
        session.send(compatibilityChecked: true)
        session.send(compatibilityChecked: true)
        #expect(session.phase == .connecting && session.phase.busy)
        #expect(link.created == 1 && link.opened == 1 && link.chunks.isEmpty)
        link.receive?(.ready)
        link.receive?(.ready)
        link.receive?(.writable)
        #expect(link.chunks.count == 1 && session.processed == 0 && session.submitted == 64)
        for _ in 0..<10 where session.phase.busy { link.receive?(.processed) }
        #expect(session.phase == .delivered && !session.phase.busy)
        #expect(session.processed == session.job.byteCount && session.processed == session.submitted)
        #expect(Data(link.chunks.joined()) == session.job.bytes)
        #expect(link.lastFlags.last == true && link.lastFlags.dropLast().allSatisfy { !$0 })
        #expect(link.closed == [false])
        session.cancel()
        session.send(compatibilityChecked: true)
        link.receive?(.ready)
        link.receive?(.failed("Tardío"))
        #expect(session.phase == .delivered && link.opened == 1 && link.closed.count == 1)
    }

    @Test func noWriteBeforeExplicitBLEServiceAndCharacteristic() throws {
        let link = DirectPrintDouble()
        let session = try link.makeSession(ble: directTestBLE())
        session.send(compatibilityChecked: true)
        #expect(session.phase == .initializingBluetooth)
        link.receive?(.ready)
        link.receive?(.searching)
        link.receive?(.ready)
        link.receive?(.connecting)
        link.receive?(.ready)
        #expect(session.phase == .connecting && link.chunks.isEmpty)
        link.receive?(.configuring)
        #expect(session.phase == .configuring && link.chunks.isEmpty)
        link.receive?(.failed("UUID incompatible"))
        link.receive?(.ready)
        #expect(session.phase == .failed("UUID incompatible"))
        #expect(link.closed == [true] && link.chunks.isEmpty)
    }

    @Test func responseGatesOneWriteAtATimeAndHonorsDelayAndMTU() throws {
        let link = DirectPrintDouble()
        link.maximumWrite = 12
        let session = try link.makeSession(ble: directTestBLE(.withResponse, chunkSize: 17), format: .escPOSGraphics)
        session.send(compatibilityChecked: true)
        link.readyBLE()
        #expect(session.processed == 0 && session.submitted == 12)
        link.now += .seconds(1)
        session.advance()
        #expect(link.chunks.count == 1)
        link.receive?(.processed)
        #expect(session.processed == 12)
        link.maximumWrite = 100
        link.now += .milliseconds(19)
        link.receive?(.writable)
        session.advance()
        #expect(link.chunks.count == 1)
        link.now += .milliseconds(1)
        session.advance()
        #expect(link.chunks.map(\.count) == [12, 17])
        for _ in 0..<20 where session.phase.busy {
            link.receive?(.processed)
            link.now += .milliseconds(20)
            session.advance()
        }
        #expect(session.phase == .delivered)
        #expect(Data(link.chunks.joined()) == session.job.bytes)
        #expect(link.closed == [false])
    }

    @Test func withoutResponseNeedsBothSpaceAndPacingAndSettlesAtEnd() throws {
        let link = DirectPrintDouble()
        let session = try link.makeSession(ble: directTestBLE(.withoutResponse, chunkSize: 40), format: .escPOS)
        link.canWrite = false
        session.send(compatibilityChecked: true)
        link.readyBLE()
        #expect(link.chunks.isEmpty)
        link.now += .milliseconds(10)
        link.canWrite = true
        link.receive?(.writable)
        #expect(session.processed == 40)
        link.now += .milliseconds(19)
        link.receive?(.writable)
        #expect(link.chunks.count == 1)
        link.canWrite = false
        link.now += .milliseconds(1)
        session.advance()
        #expect(link.chunks.count == 1)
        link.canWrite = true
        link.receive?(.writable)
        #expect(link.chunks.count == 2)
        for _ in 0..<2 {
            link.now += .milliseconds(20)
            session.advance()
        }
        #expect(link.chunks.map(\.count) == [40, 40, 40, 16])
        #expect(Data(link.chunks.joined()) == session.job.bytes)
        #expect(session.phase == .draining && session.phase.busy)
        link.now += .milliseconds(499)
        link.receive?(.writable)
        #expect(link.closed.isEmpty)
        link.canWrite = false
        link.now += .milliseconds(1)
        session.advance()
        #expect(link.closed.isEmpty)
        link.canWrite = true
        link.receive?(.writable)
        #expect(session.phase == .delivered && link.closed == [false])
    }

    @Test func cancellationAndFailureKeepUncertainInFlightBytes() throws {
        for cancel in [true, false] {
            let link = DirectPrintDouble()
            let session = try link.makeSession()
            session.send(compatibilityChecked: true)
            link.receive?(.ready)
            link.receive?(.processed)
            #expect(session.processed == 64 && session.submitted == 128)
            if cancel { session.cancel() } else { link.receive?(.failed("Corte")) }
            session.cancel()
            link.receive?(.processed)
            link.receive?(.ready)
            link.now += .seconds(60)
            session.advance()
            session.send(compatibilityChecked: true)
            #expect(session.phase == (cancel ? .cancelled : .failed("Corte")))
            #expect(session.processed == 64 && session.submitted == 128)
            #expect(!session.phase.busy && link.opened == 1 && link.closed == [true] && link.chunks.count == 2)
        }
    }

    @Test func cancelBeforeReadyDuringPauseAndAfterLastUnacknowledgedWrite() throws {
        for count in [0, 1, 3] {
            let link = DirectPrintDouble()
            let session = try link.makeSession(ble: directTestBLE(.withoutResponse, chunkSize: 64), format: .escPOS)
            session.send(compatibilityChecked: true)
            if count > 0 { link.readyBLE() }
            if count == 3 {
                for _ in 0..<2 {
                    link.now += .milliseconds(20)
                    session.advance()
                }
                #expect(session.phase == .draining)
            }
            session.cancel()
            link.readyBLE()
            link.now += .seconds(30)
            link.receive?(.writable)
            session.advance()
            #expect(session.phase == .cancelled)
            #expect(link.chunks.count == count && link.closed == [true])
        }
    }

    @Test func deadlinesCannotBeExtendedByRepeatedEventsOrLateReadiness() throws {
        for step in 0...5 {
            let link = DirectPrintDouble()
            let session = try link.makeSession(ble: step == 0 ? nil : directTestBLE())
            session.send(compatibilityChecked: true)
            if step >= 2 { link.receive?(.searching) }
            if step >= 3 { link.receive?(.connecting) }
            if step >= 4 { link.receive?(.configuring) }
            if step == 5 { link.receive?(.ready) }
            let limit = step == 0 ? 30 : step == 1 ? 60 : 15
            link.now += .seconds(limit) - .milliseconds(1)
            session.advance()
            #expect(session.phase.busy)
            link.now += .milliseconds(1)
            if step == 0 { link.receive?(.ready) }
            else if step == 5 { link.receive?(.processed) }
            else { session.advance() }
            guard case .timedOut = session.phase else { Issue.record("Faltó el vencimiento del paso \(step)"); continue }
            #expect(session.processed == 0 && link.closed == [true])
            #expect(link.chunks.count == (step == 5 ? 1 : 0))
        }
    }

    @Test func blockedBufferAndInvalidWriteLimitStopWithoutSending() throws {
        for invalid in [true, false] {
            let link = DirectPrintDouble()
            link.maximumWrite = invalid ? 0 : 32
            link.canWrite = invalid
            let session = try link.makeSession(ble: directTestBLE(.withoutResponse))
            session.send(compatibilityChecked: true)
            link.readyBLE()
            for _ in 0..<15 {
                link.now += .seconds(1)
                link.receive?(.writable)
            }
            if invalid {
                guard case .failed = session.phase else { Issue.record("Se ignoró el máximo inválido"); return }
            } else {
                guard case .timedOut = session.phase else { Issue.record("No venció la espera por espacio"); return }
            }
            #expect(link.closed == [true] && link.chunks.isEmpty && session.submitted == 0)
        }
    }

    @Test func submittingTheLastChunkAloneNeverCompletesTheJob() throws {
        for mode in [DirectBLEWrite.withResponse, .withoutResponse] {
            let link = DirectPrintDouble()
            link.maximumWrite = 512
            let session = try link.makeSession(ble: directTestBLE(mode, chunkSize: 512), format: .escPOS)
            session.send(compatibilityChecked: true)
            link.readyBLE()
            #expect(session.phase.busy && session.submitted == session.job.byteCount)
            #expect(link.chunks == [session.job.bytes] && link.lastFlags == [true])
            #expect(session.processed == (mode == .withResponse ? 0 : session.job.byteCount))
            link.receive?(.failed("Corte al final"))
            link.now += .seconds(30)
            link.receive?(.processed)
            link.receive?(.writable)
            session.advance()
            #expect(session.phase == .failed("Corte al final") && link.closed == [true])
            #expect(link.chunks.count == 1)
        }
    }
}
