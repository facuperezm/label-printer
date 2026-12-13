import Foundation

public struct LabelDocument: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var elements: [LabelElement]

    public init(id: UUID = UUID(), name: String, elements: [LabelElement] = []) {
        self.id = id
        self.name = name
        self.elements = elements
    }

    public func duplicate(named name: String) -> Self {
        LabelDocument(name: name, elements: elements)
    }
}

public struct LabelText: Equatable, Codable, Sendable {
    public enum Family: String, CaseIterable, Codable, Sendable {
        case sans, serif, mono, rounded

        public var title: String {
            switch self {
            case .sans: "Helvetica Neue"
            case .serif: "Baskerville"
            case .mono: "Monoespaciada"
            case .rounded: "Redondeada"
            }
        }
    }

    public enum Weight: String, CaseIterable, Codable, Sendable {
        case regular = "HelveticaNeue"
        case medium = "HelveticaNeue-Medium"
        case bold = "HelveticaNeue-Bold"

        public var title: String {
            switch self {
            case .regular: "Normal"
            case .medium: "Media"
            case .bold: "Negrita"
            }
        }
    }

    public enum Alignment: String, CaseIterable, Codable, Sendable {
        case left, center, right
    }

    public var value: String
    public var size: Int
    public var weight: Weight
    public var spacing: Double
    public var alignment: Alignment = .center
    public var family: Family

    public init(_ value: String, size: Int = 20, weight: Weight = .regular, spacing: Double = 0,
                family: Family = .sans) {
        self.value = value
        self.size = size
        self.weight = weight
        self.spacing = spacing
        self.family = family
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        value = try fields.decode(String.self, forKey: .value)
        size = try fields.decode(Int.self, forKey: .size)
        weight = try fields.decode(Weight.self, forKey: .weight)
        spacing = try fields.decode(Double.self, forKey: .spacing)
        alignment = try fields.decode(Alignment.self, forKey: .alignment)
        family = try fields.decodeIfPresent(Family.self, forKey: .family) ?? .sans
    }
}

/// Anchors in a 228 × 96 reference frame, top left, before roll calibration.
public struct LabelElement: Identifiable, Codable, Equatable, Sendable {
    public enum Content: Equatable, Codable, Sendable {
        case text(LabelText)
        case line
        case image(Data)
    }

    public var id: UUID
    public var content: Content
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    // Missing flags keep older templates editable and visible. Omit default values on disk.
    private var hidden: Bool?
    private var locked: Bool?
    public var isHidden: Bool {
        get { hidden == true }
        set { hidden = newValue ? true : nil }
    }
    public var isLocked: Bool {
        get { locked == true }
        set { locked = newValue ? true : nil }
    }
    public var isEditable: Bool { !isHidden && !isLocked }

    public init(_ content: Content, x: Int = 114, y: Int = 48, width: Int = 70, height: Int = 2) {
        id = UUID()
        self.content = content
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var title: String {
        switch content {
        case .text(let text): text.value.isEmpty ? "Texto vacío" : text.value
        case .line: "Línea"
        case .image: "Imagen"
        }
    }

    public func anchor(on roll: RollProfile) -> CGPoint {
        CGPoint(x: x + roll.size.originX + roll.offsetX, y: y + roll.size.originY + roll.offsetY)
    }
}
