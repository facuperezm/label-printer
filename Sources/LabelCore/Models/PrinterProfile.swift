import Foundation

public struct BLESettings: Codable, Equatable, Sendable {
    public var deviceName: String
    /// Set only when the operator chooses a discovered device. Never part of a shared design.
    public var peripheralID: UUID?
    public var chunkLimit = 90
    public var chunkDelayMs = 35
    public var readyDelayMs = 300
    public var preambleDelayMs = 200
    public var connectionTimeoutMs = 15_000
    public var confirmationTimeoutMs = 8_000
    public var creditRecoveryMs = 1_100
    public var disconnectDelayMs = 500
    /// Experimental. Zero disables writes without a credit.
    public var maxCreditRecoveries = 3

    public init(deviceName: String = "", peripheralID: UUID? = nil) {
        self.deviceName = deviceName
        self.peripheralID = peripheralID
    }

    public var isValid: Bool {
        !deviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && hasValidTimings
    }

    public func matches(id: UUID, name: String?, advertised: String?) -> Bool {
        guard isValid else { return false }
        if let peripheralID { return id == peripheralID }
        return name == deviceName || advertised == deviceName
    }

    var hasValidTimings: Bool {
        (1...90).contains(chunkLimit)
            && (1...1_000).contains(chunkDelayMs)
            && (0...5_000).contains(readyDelayMs)
            && (0...5_000).contains(preambleDelayMs)
            && (1_000...120_000).contains(connectionTimeoutMs)
            && (1_000...60_000).contains(confirmationTimeoutMs)
            && (100...10_000).contains(creditRecoveryMs)
            && (0...5_000).contains(disconnectDelayMs)
            && (0...10).contains(maxCreditRecoveries)
    }
}

public struct RollProfile: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var size: CanvasSize = .standard
    public var offsetX: Int = 4
    public var offsetY: Int = 3
    public var threshold: UInt8 = 130
    // Only measurements entered by the user are stored here.
    public var measuredWidthMM: Double?
    public var measuredHeightMM: Double?
    public var gapMM: Double?

    public init(id: UUID = UUID(), name: String = "Precortado") {
        self.id = id
        self.name = name
    }

    public static let estimatedWidthMM = 30
    public static let estimatedHeightMM = 14
    public static let estimatedDPI = 203

    public func adjusted(left: Double, right: Double, top: Double, bottom: Double) -> Self {
        var next = self
        guard [left, right, top, bottom].allSatisfy({ (0...100).contains($0) }) else { return self }
        let estimatedDotsPerMM = 8.0
        next.offsetX = min(114, max(-114, offsetX + Int(((right - left) * estimatedDotsPerMM / 2).rounded())))
        next.offsetY = min(48, max(-48, offsetY + Int(((bottom - top) * estimatedDotsPerMM / 2).rounded())))
        return next
    }
}

public struct PrinterProfile: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var ble = BLESettings()
    public var rolls: [RollProfile]
    public var activeRollID: UUID

    public var isSystem: Bool { ble.deviceName.isEmpty && ble.peripheralID == nil }
    public var displayName: String { isSystem ? "Impresoras del Mac" : ble.deviceName }

    public init(ble: BLESettings = .init()) {
        self.ble = ble
        let roll = RollProfile()
        rolls = [roll]
        activeRollID = roll.id
    }

    public static var system: Self {
        var profile = Self()
        profile.roll.name = "Etiqueta"
        profile.roll.offsetX = 0
        profile.roll.offsetY = 0
        return profile
    }

    public var roll: RollProfile {
        get { rolls.first { $0.id == activeRollID } ?? rolls.first ?? RollProfile() }
        set {
            if let index = rolls.firstIndex(where: { $0.id == newValue.id }) {
                rolls[index] = newValue
            } else {
                rolls.append(newValue)
            }
            activeRollID = newValue.id
        }
    }
}
