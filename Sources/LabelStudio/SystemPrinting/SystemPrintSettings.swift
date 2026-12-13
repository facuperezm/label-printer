import Foundation
import LabelCore

/// Las medidas corresponden al lienzo completo, incluidos sus bordes blancos.
struct SystemPrintSettings: Codable, Equatable {
    enum Position: String, Codable { case centered, topLeft }

    static let pointsPerMM = 72.0 / 25.4
    static let defaultDotsPerMM = 8.0
    static let sizeRange = 1.0...500.0
    static let marginRange = 0.0...500.0

    var widthMM: Double
    var heightMM: Double
    var keepsProportions = true
    var position = Position.centered
    var leftMM = 0.0
    var topMM = 0.0

    init(canvas: CanvasSize) {
        widthMM = Double(canvas.width) / Self.defaultDotsPerMM
        heightMM = Double(canvas.height) / Self.defaultDotsPerMM
    }

    var sizeInPoints: CGSize {
        CGSize(width: widthMM * Self.pointsPerMM, height: heightMM * Self.pointsPerMM)
    }

    func validSize(for canvas: CanvasSize) -> Bool {
        Self.sizeRange.contains(widthMM) && Self.sizeRange.contains(heightMM) &&
        (!keepsProportions || abs(heightMM - widthMM * Double(canvas.height) / Double(canvas.width)) < 1e-8)
    }

    var validMargins: Bool {
        Self.marginRange.contains(leftMM) && Self.marginRange.contains(topMM)
    }

    // Se guarda únicamente la geometría de cada formato, sin nombres, rutas ni datos de la impresora.
    private static func key(for canvas: CanvasSize) -> String {
        "SystemPrint.v1.\(canvas.width)x\(canvas.height)"
    }

    static func load(for canvas: CanvasSize, from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: key(for: canvas)),
              let saved = try? JSONDecoder().decode(Self.self, from: data),
              saved.validSize(for: canvas), saved.validMargins else { return Self(canvas: canvas) }
        return saved
    }

    func save(for canvas: CanvasSize, to defaults: UserDefaults = .standard) {
        guard validSize(for: canvas), validMargins, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key(for: canvas))
    }
}

/// Conserva el texto en edición sin redondear la medida que va al PDF o a AppKit.
struct SystemPrintDraft {
    enum Field { case width, height, density, left, top }

    let canvas: CanvasSize
    private(set) var settings: SystemPrintSettings
    private var input: [Field: String] = [:]

    init(canvas: CanvasSize, settings: SystemPrintSettings? = nil) {
        self.canvas = canvas
        self.settings = settings ?? SystemPrintSettings(canvas: canvas)
    }

    var validSize: Bool {
        settings.validSize(for: canvas) && [.width, .height, .density].allSatisfy(isValid)
    }

    var validMargins: Bool {
        settings.position == .centered || (settings.validMargins && isValid(.left) && isValid(.top))
    }

    private func isValid(_ field: Field) -> Bool {
        guard let text = input[field] else { return true }
        return number(text, for: field) != nil
    }

    static func format(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "es_AR")).grouping(.never).precision(.fractionLength(0...3)))
    }

    private func number(_ text: String, for field: Field) -> Double? {
        let digits = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard digits.allSatisfy({ $0 == "." || ("0"..."9").contains($0) }),
              let value = Double(digits), value.isFinite else { return nil }
        switch field {
        case .width, .height: return SystemPrintSettings.sizeRange.contains(value) ? value : nil
        case .left, .top: return SystemPrintSettings.marginRange.contains(value) ? value : nil
        case .density:
            guard value > 0, SystemPrintSettings.sizeRange.contains(Double(canvas.width) / value),
                  SystemPrintSettings.sizeRange.contains(Double(canvas.height) / value) else { return nil }
            return value
        }
    }

    func text(_ field: Field) -> String {
        if let text = input[field] { return text }
        let value: Double = switch field {
        case .width: settings.widthMM
        case .height: settings.heightMM
        case .density: Double(canvas.width) / settings.widthMM
        case .left: settings.leftMM
        case .top: settings.topMM
        }
        return value.isFinite ? Self.format(value) : ""
    }

    mutating func edit(_ field: Field, _ text: String) {
        input[field] = text
        guard let value = number(text, for: field) else { return }
        let width = Double(canvas.width), height = Double(canvas.height)
        switch field {
        case .width:
            settings.widthMM = value
            if settings.keepsProportions {
                settings.heightMM = value * height / width
                input[.height] = nil
                input[.density] = nil
            }
        case .height:
            settings.heightMM = value
            if settings.keepsProportions {
                settings.widthMM = value * width / height
                input[.width] = nil
                input[.density] = nil
            }
        case .density:
            settings.widthMM = width / value
            settings.heightMM = height / value
            input[.width] = nil
            input[.height] = nil
        case .left: settings.leftMM = value
        case .top: settings.topMM = value
        }
    }

    mutating func keepProportions(_ enabled: Bool) {
        settings.keepsProportions = enabled
        input[.density] = nil
        if enabled {
            settings.heightMM = settings.widthMM * Double(canvas.height) / Double(canvas.width)
            input[.height] = nil
        }
    }

    mutating func place(_ position: SystemPrintSettings.Position) {
        settings.position = position
    }
}
