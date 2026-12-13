import Foundation
import Testing
@testable import LabelCore

struct L11TransferTests {
    private func transfer(_ settings: BLESettings = .init(), credits: UInt8 = 100) throws -> L11Transfer {
        let gray = (0..<(228 * 96)).map { UInt8($0 % 256) }
        let job = try L11Job(bitmap: MonochromeBitmap(gray: gray))
        var session = L11Transfer(job: job, settings: settings)
        if credits > 0 { session.receive(.control, Data([1, credits])) }
        session.ready(at: 0)
        return session
    }

    @Test func honorsDelaysAndTransportLimits() throws {
        var session = try transfer()
        #expect(session.next(at: 0, canSend: true, maximum: 512) == .wait(until: 300))
        #expect(session.next(at: 300, canSend: true, maximum: 512) == .write(session.job.preamble))
        #expect(session.credits == 99)
        #expect(session.next(at: 499, canSend: true, maximum: 512) == .wait(until: 500))
        let first = session.next(at: 500, canSend: true, maximum: 512)
        #expect(first == .write(session.job.payload.prefix(90)))
        #expect(session.next(at: 501, canSend: true, maximum: 512) == .wait(until: 535))
        session.receive(.control, Data([2, 23, 0]))
        #expect(session.mtuLimit == 20)
        #expect(session.next(at: 535, canSend: true, maximum: 90) == .write(session.job.payload.subdata(in: 90..<110)))
        session.receive(.control, Data([2, 3, 0]))
        #expect(session.mtuLimit == 20)
        session.receive(.control, Data([2, 12, 1]))
        #expect(session.mtuLimit == 265)
        #expect(session.next(at: 570, canSend: true, maximum: 18) == .write(session.job.payload.subdata(in: 110..<128)))
    }

    @Test func splitPreambleAndBackpressure() throws {
        var session = try transfer(credits: 2)
        #expect(session.next(at: 300, canSend: false, maximum: 10) == .wait(until: 15_300))
        #expect(session.credits == 2)
        #expect(session.sent == 0)
        #expect(session.next(at: 350, canSend: true, maximum: 10) == .write(session.job.preamble.prefix(10)))
        #expect(session.next(at: 384, canSend: true, maximum: 10) == .wait(until: 385))
        #expect(session.next(at: 385, canSend: true, maximum: 10) == .write(session.job.preamble.suffix(9)))
        #expect(session.next(at: 415, canSend: true, maximum: 10) == .wait(until: 585))
        #expect(session.credits == 0)
        #expect(session.next(at: 585, canSend: true, maximum: 10) == .wait(until: 1_685))
        session.receive(.control, Data([1, 4]))
        #expect(session.next(at: 600, canSend: true, maximum: 10) == .write(session.job.payload.prefix(10)))
        #expect(session.credits == 3)
    }

    @Test func partialDisconnectIsTerminalEvenAfterEarlyAA() throws {
        var session = try transfer()
        _ = session.next(at: 300, canSend: true, maximum: 512)
        _ = session.next(at: 500, canSend: true, maximum: 512)
        session.receive(.rx, Data([0xAA]))
        let result = session.stop("Desconectada")
        #expect(result.sent == 109)
        #expect(result.phase == .failed)
        #expect(session.next(at: 800, canSend: true, maximum: 512) == .finish(result))
        #expect(session.stop("Otro corte") == result)
    }

    @Test(arguments: [true, false])
    func confirmationDuringOrAfterPayload(early: Bool) throws {
        var session = try transfer()
        var stream = Data()
        var time = 0
        for _ in 0..<100 {
            switch session.next(at: time, canSend: true, maximum: 512) {
            case .wait(let until):
                if session.progress.phase == .waiting {
                    #expect(!early)
                    session.receive(.rx, Data([0xAA]))
                } else { time = until }
            case .write(let bytes):
                stream.append(bytes)
                if early && stream.count == 109 { session.receive(.rx, Data([0xAA])) }
            case .finish(let result):
                #expect(result.phase == .confirmed)
                #expect(result.sent == 2769)
                #expect(result.notifications.last?.hex == "AA")
                #expect(stream == session.job.preamble + session.job.payload)
                return
            }
        }
        Issue.record("El trabajo no terminó")
    }

    @Test func noImplicitRetryAfterTimeout() throws {
        var session = try transfer()
        var time = 0
        session.receive(.rx, Data([0xAA]))
        session.receive(.control, Data([0xAA]))
        session.receive(.rx, Data([0x4F, 0x4B]))
        for _ in 0..<100 {
            if session.sent == session.job.byteCount { break }
            if case .wait(let until) = session.next(at: time, canSend: true, maximum: 90) { time = until }
        }
        session.receive(.rx, Data([0x4B]))
        session.receive(.rx, Data([0x01, 0xAA]))
        #expect(session.sent == 2769)
        #expect(session.next(at: time, canSend: true, maximum: 90) == .wait(until: time + 8_000))
        let action = session.next(at: time + 8_000, canSend: false, maximum: 90)
        guard case .finish(let result) = action else { Issue.record("Faltó el timeout"); return }
        #expect(result.phase == .unconfirmed)
        #expect(result.notifications.last?.hex == "01 AA")
        session.receive(.rx, Data([0xAA]))
        #expect(session.next(at: time + 60_000, canSend: true, maximum: 90) == action)
    }

    @Test func creditRecoveryIsBoundedAndRequiresWritableBuffer() throws {
        var settings = BLESettings()
        settings.maxCreditRecoveries = 1
        var session = try transfer(settings, credits: 0)
        #expect(session.next(at: 300, canSend: true, maximum: 512) == .wait(until: 1_400))
        #expect(session.next(at: 1_400, canSend: false, maximum: 512) == .wait(until: 16_400))
        #expect(session.next(at: 1_405, canSend: true, maximum: 512) == .write(session.job.preamble))
        #expect(session.credits == 0)
        #expect(session.next(at: 1_605, canSend: true, maximum: 512) == .wait(until: 2_705))
        let action = session.next(at: 2_705, canSend: true, maximum: 512)
        guard case .finish(let result) = action else { Issue.record("Faltó el límite"); return }
        #expect(result.sent == 19)
        #expect(result.phase == .failed)
        #expect(result.recoveryCount == 1)
    }

    @Test func disabledRecoveryAndBufferWatchdog() throws {
        var settings = BLESettings()
        settings.maxCreditRecoveries = 0
        var session = try transfer(settings, credits: 0)
        _ = session.next(at: 300, canSend: true, maximum: 512)
        guard case .finish(let result) = session.next(at: 1_400, canSend: true, maximum: 512) else {
            Issue.record("Se escribió sin créditos"); return
        }
        #expect(result.sent == 0)
        var blocked = try transfer()
        _ = blocked.next(at: 300, canSend: false, maximum: 512)
        guard case .finish(let stalled) = blocked.next(at: 15_300, canSend: false, maximum: 512) else {
            Issue.record("El búfer quedó bloqueado"); return
        }
        #expect(stalled.phase == .failed)
    }
}
