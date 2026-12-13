import Foundation

public enum PrintPhase: String, Codable, Sendable {
    case disconnected, permission, initializing, scanning, connecting, configuring, ready, sending, waiting
    case confirmed, unconfirmed, failed, cancelled, verified, interrupted

    public var title: String {
        switch self {
        case .disconnected: "Desconectada"
        case .permission: "Esperando permiso de Bluetooth"
        case .initializing: "Iniciando Bluetooth"
        case .scanning: "Buscando impresora"
        case .connecting: "Conectando"
        case .configuring: "Configurando impresora"
        case .ready: "Impresora lista"
        case .sending: "Enviando"
        case .waiting: "Esperando confirmación"
        case .confirmed: "Impresión confirmada"
        case .unconfirmed: "Enviado, sin confirmación"
        case .failed: "Error de impresión"
        case .cancelled: "Envío cancelado"
        case .verified: "Conexión verificada"
        case .interrupted: "Resultado desconocido"
        }
    }
}

public struct PrintProgress: Equatable, Sendable {
    public var phase: PrintPhase
    public var sent: Int
    public var total: Int

    public init(phase: PrintPhase = .disconnected, sent: Int = 0, total: Int = 0) {
        self.phase = phase
        self.sent = sent
        self.total = total
    }
}

public struct PrinterNotification: Codable, Equatable, Sendable {
    public enum Channel: String, Codable, Sendable { case rx = "FF01", control = "FF03" }
    public let channel: Channel
    public let data: Data
    public var hex: String { data.map { String(format: "%02X", $0) }.joined(separator: " ") }
}

public struct PrintResult: Codable, Equatable, Sendable {
    public let phase: PrintPhase
    public let detail: String
    public let sent: Int
    public let total: Int
    public let notifications: [PrinterNotification]
    public let recoveryCount: Int?

    public var progress: PrintProgress { PrintProgress(phase: phase, sent: sent, total: total) }
    public var needsPaperCheck: Bool {
        phase == .interrupted || (sent > 0 && phase != .confirmed)
    }

    public init(phase: PrintPhase, detail: String, sent: Int, total: Int,
                notifications: [PrinterNotification] = [], recoveryCount: Int? = 0) {
        self.phase = phase
        self.detail = detail
        self.sent = sent
        self.total = total
        self.notifications = notifications
        self.recoveryCount = recoveryCount
    }
}
