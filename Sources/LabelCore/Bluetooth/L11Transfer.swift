import Foundation

/// A serial transfer driven by monotonic milliseconds. No sleeps, BLE objects or wall clock here.
struct L11Transfer {
    enum Action: Equatable {
        case wait(until: Int)
        case write(Data)
        case finish(PrintResult)
    }

    let job: L11Job
    let settings: BLESettings
    private(set) var sent = 0
    private(set) var credits = 0
    private(set) var mtuLimit: Int?
    private(set) var notifications: [PrinterNotification] = []
    private var noCreditWrites = 0
    private var totalRecoveries = 0
    private var nextWriteAt: Int?
    private var blockedSince: Int?
    private var creditWaitSince: Int?
    private var confirmationDeadline: Int?
    private var acknowledged = false
    private var result: PrintResult?

    init(job: L11Job, settings: BLESettings) {
        self.job = job
        self.settings = settings
    }

    var progress: PrintProgress {
        if let result { return result.progress }
        let phase: PrintPhase = sent == 0 ? .ready : (sent == job.byteCount ? .waiting : .sending)
        return PrintProgress(phase: phase, sent: sent, total: job.byteCount)
    }

    mutating func ready(at now: Int) {
        if nextWriteAt == nil { nextWriteAt = now + settings.readyDelayMs }
    }

    mutating func receive(_ channel: PrinterNotification.Channel, _ data: Data) {
        guard result == nil else { return }
        notifications.append(.init(channel: channel, data: data))
        let bytes = Array(data)
        switch channel {
        case .rx:
            // Ignore status from activation, and codes not verified on this device.
            if sent > job.preamble.count, bytes == [0xAA] { acknowledged = true }
        case .control:
            if bytes.count >= 2, bytes[0] == 1, bytes[1] > 0 {
                credits += Int(bytes[1])
                noCreditWrites = 0
                creditWaitSince = nil
            } else if bytes.count >= 3, bytes[0] == 2 {
                let mtu = Int(bytes[1]) + 256 * Int(bytes[2])
                if mtu > 3 { mtuLimit = mtu - 3 }
            }
        }
    }

    /// A write action must be submitted synchronously by the delegate before calling next again.
    mutating func next(at now: Int, canSend: Bool, maximum: Int) -> Action {
        if let result { return .finish(result) }
        if let deadline = confirmationDeadline {
            if acknowledged { return .finish(complete(.confirmed, "La impresora respondió AA por FF01.")) }
            if now >= deadline { return .finish(unconfirmed()) }
            return .wait(until: deadline)
        }
        guard let nextWriteAt else { return .finish(stop("La impresora no está lista.")) }
        guard now >= nextWriteAt else { return .wait(until: nextWriteAt) }
        let limit = min(settings.chunkLimit, mtuLimit ?? 90, maximum)
        guard limit > 0 else { return .finish(stop("El límite de escritura de Bluetooth no es válido.")) }
        guard canSend else {
            let start = blockedSince ?? now
            blockedSince = start
            let deadline = start + settings.connectionTimeoutMs
            guard now < deadline else { return .finish(stop("Bluetooth no liberó el búfer de escritura.")) }
            return .wait(until: deadline)
        }
        blockedSince = nil
        if credits == 0 {
            let start = creditWaitSince ?? now
            creditWaitSince = start
            let deadline = start + settings.creditRecoveryMs
            guard now >= deadline else { return .wait(until: deadline) }
            guard noCreditWrites < settings.maxCreditRecoveries else {
                return .finish(stop("No llegaron créditos por FF03. Revisá la impresora antes de volver a imprimir."))
            }
            noCreditWrites += 1
            totalRecoveries += 1
        } else {
            credits -= 1
        }
        creditWaitSince = nil

        let preamble = sent < job.preamble.count
        let block = preamble ? job.preamble : job.payload
        let offset = preamble ? sent : sent - job.preamble.count
        let chunk = block.subdata(in: offset..<min(offset + limit, block.count))
        sent += chunk.count
        let pause = sent == job.preamble.count ? max(settings.chunkDelayMs, settings.preambleDelayMs) : settings.chunkDelayMs
        self.nextWriteAt = now + pause
        if sent == job.byteCount { confirmationDeadline = now + settings.confirmationTimeoutMs }
        return .write(chunk)
    }

    mutating func stop(_ reason: String, cancelled: Bool = false) -> PrintResult {
        if let result { return result }
        if sent == job.byteCount {
            return acknowledged ? complete(.confirmed, "La impresora respondió AA por FF01.") : unconfirmed()
        }
        let warning = sent == 0 ? "" : " Se enviaron \(sent) de \(job.byteCount) bytes. Revisá el papel. El envío no se reanudará."
        return complete(cancelled ? .cancelled : .failed, reason + warning)
    }

    private mutating func unconfirmed() -> PrintResult {
        complete(.unconfirmed, "No llegó AA por FF01. Revisá el papel antes de imprimir otra vez.")
    }

    private mutating func complete(_ phase: PrintPhase, _ detail: String) -> PrintResult {
        let final = PrintResult(phase: phase, detail: detail, sent: sent, total: job.byteCount,
                                notifications: notifications, recoveryCount: totalRecoveries)
        result = final
        return final
    }
}
