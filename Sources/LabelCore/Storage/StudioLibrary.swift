import Foundation

public enum DesignSelection: Hashable, Codable, Sendable {
    case template(LabelTemplate)
    case saved(UUID)
}

public struct StudioLibrary: Codable, Equatable, Sendable {
    public let version: Int
    public var designs: [LabelDocument] = []
    public var selection: DesignSelection = .template(.orbit)
    public var printers: [PrinterProfile]
    public var activePrinterID: UUID
    public var hidePrintPreviews: Bool?
    private var systemSizes: [UUID: CanvasSize]?

    public init() {
        version = 1
        let printer = PrinterProfile.system
        activePrinterID = printer.id
        printers = [printer]
    }

    public var printer: PrinterProfile {
        get { printers.first { $0.id == activePrinterID } ?? printers.first ?? PrinterProfile() }
        set {
            if let index = printers.firstIndex(where: { $0.id == newValue.id }) {
                printers[index] = newValue
            } else {
                printers.append(newValue)
            }
            activePrinterID = newValue.id
        }
    }

    /// Add the system route lazily so a library from the first release keeps the same selection.
    public mutating func selectSystemPrinter() {
        if let current = printers.first(where: { $0.isSystem }) {
            activePrinterID = current.id
        } else {
            printer = .system
        }
    }

    /// The Mac route can hold several page sizes. L11 always takes the physical roll's format.
    public mutating func useSystemSize(_ size: CanvasSize) {
        selectSystemPrinter()
        if printer.roll.size == size { return }
        if let roll = printer.rolls.first(where: { $0.size == size }) {
            printer.activeRollID = roll.id
        } else {
            var paper = PrinterProfile.system.roll
            paper.size = size
            paper.name = "\(size.width) × \(size.height) px"
            printer.roll = paper
        }
    }

    public func paper(for designID: UUID) -> RollProfile {
        var paper = printer.roll
        if printer.isSystem, let size = systemSizes?[designID], size != paper.size {
            if let match = printer.rolls.first(where: { $0.size == size }) { return match }
            paper = PrinterProfile.system.roll
            paper.size = size
        }
        return paper
    }

    mutating func restoreSystemSize() {
        guard printer.isSystem, case let .saved(id) = selection, let size = systemSizes?[id] else { return }
        useSystemSize(size)
    }

    mutating func rememberSystemSize() {
        guard printer.isSystem, case let .saved(id) = selection else { return }
        if systemSizes == nil { systemSizes = [:] }
        let size = printer.roll.size
        systemSizes?[id] = size
    }

    public mutating func selectBluetoothPrinter(_ settings: BLESettings) {
        guard settings.isValid else { return }
        if var current = printers.first(where: {
            !$0.isSystem && ($0.ble.peripheralID != nil && settings.peripheralID != nil
                ? $0.ble.peripheralID == settings.peripheralID : $0.ble.deviceName == settings.deviceName)
        }) {
            if let id = settings.peripheralID {
                current.ble.peripheralID = id
                current.ble.deviceName = settings.deviceName
            }
            printer = current
        } else {
            printer = PrinterProfile(ble: settings)
        }
    }

    public func uniqueName(_ base: String) -> String {
        let taken = Set(designs.map { $0.name.lowercased() })
        if !taken.contains(base.lowercased()) { return base }
        var suffix = 2
        while taken.contains("\(base.lowercased()) \(suffix)") { suffix += 1 }
        return "\(base) \(suffix)"
    }

    public mutating func save(_ document: LabelDocument) {
        if let index = designs.firstIndex(where: { $0.id == document.id }) {
            designs[index] = document
        } else {
            designs.insert(document, at: 0)
        }
        selection = .saved(document.id)
        rememberSystemSize()
    }

    public mutating func remove(_ id: UUID) {
        designs.removeAll { $0.id == id }
        systemSizes?[id] = nil
        if selection == .saved(id) { selection = .template(.travel) }
    }

    var isValid: Bool {
        guard version == 1, printers.contains(where: { $0.id == activePrinterID }),
              Set(printers.map(\.id)).count == printers.count,
              Set(designs.map(\.id)).count == designs.count else { return false }
        if case .saved(let id) = selection, !designs.contains(where: { $0.id == id }) { return false }
        for printer in printers {
            guard printer.isSystem ? printer.ble.hasValidTimings : printer.ble.isValid,
                  printer.rolls.contains(where: { $0.id == printer.activeRollID }),
                  Set(printer.rolls.map(\.id)).count == printer.rolls.count,
                  printer.rolls.allSatisfy({ (printer.isSystem || $0.size.supportsL11)
                      && (-114...114).contains($0.offsetX) && (-48...48).contains($0.offsetY) })
            else { return false }
        }
        for document in designs {
            guard Set(document.elements.map(\.id)).count == document.elements.count else { return false }
            for element in document.elements {
                guard (-4096...4096).contains(element.x), (-4096...4096).contains(element.y),
                      (1...4096).contains(element.width), (1...4096).contains(element.height)
                else { return false }
                if case .text(let text) = element.content {
                    guard (1...512).contains(text.size), (-10...50).contains(text.spacing) else { return false }
                }
            }
        }
        return true
    }
}

public struct PrintRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let name: String
    public let printer: String
    public let roll: String
    public let copy: Int
    public let copies: Int
    public let preview: Data?
    public let result: PrintResult

    public init(name: String, printer: String, roll: String, copy: Int, copies: Int,
                preview: Data?, result: PrintResult) {
        id = UUID()
        date = Date()
        self.name = name
        self.printer = printer
        self.roll = roll
        self.copy = copy
        self.copies = copies
        self.preview = preview
        self.result = result
    }
}
