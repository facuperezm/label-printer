import Foundation

public enum LabelTemplate: String, Codable, Identifiable, CaseIterable, Sendable {
    case orbit = "Órbita"
    case pantry = "Despensa"
    case inventory = "Inventario"
    case travel = "Viaje"
    case vichy = "Vichy"
    case althea = "Dr. Althea"

    public var id: String { rawValue }

    public var document: LabelDocument {
        let rows: [(LabelText, Int)]
        switch self {
        case .orbit:
            var elements: [LabelElement] = []
            if let planet = OrbitalArtwork.planet {
                elements.append(LabelElement(.image(planet), x: 49, y: 48, width: 84, height: 80))
            }
            elements.append(LabelElement(.text(LabelText("ÓRBITA", size: 29, weight: .bold, spacing: 2)), x: 156, y: 24))
            elements.append(LabelElement(.text(LabelText("Sérum nocturno", size: 16, weight: .medium, spacing: 0.1)), x: 156, y: 51))
            if let phases = OrbitalArtwork.phases {
                elements.append(LabelElement(.image(phases), x: 129, y: 73, width: 66, height: 12))
            }
            elements.append(LabelElement(.text(LabelText("30 mL", size: 15, weight: .bold, spacing: 0.05)), x: 193, y: 73))
            return LabelDocument(name: rawValue, elements: elements)
        case .pantry:
            return LabelDocument(name: rawValue, elements: [
                LabelElement(.text(LabelText("COSECHA", size: 13, weight: .bold, spacing: 3.3)), y: 14),
                LabelElement(.line, x: 41, y: 14, width: 36),
                LabelElement(.line, x: 187, y: 14, width: 36),
                LabelElement(.text(LabelText("Café de finca", size: 33, weight: .medium, family: .serif)), y: 44),
                LabelElement(.text(LabelText("MOLIDO  /  250 g", size: 15, weight: .medium, spacing: 0.7, family: .mono)), y: 76),
            ])
        case .inventory:
            return LabelDocument(name: rawValue, elements: [
                LabelElement(.text(LabelText("07", size: 52, weight: .bold, family: .rounded)), x: 44, y: 48),
                LabelElement(.line, x: 86, y: 48, width: 3, height: 66),
                LabelElement(.text(LabelText("ESTUDIO", size: 14, weight: .medium, spacing: 2.2, family: .mono)), x: 154, y: 21),
                LabelElement(.text(LabelText("CABLES", size: 26, weight: .bold)), x: 154, y: 47),
                LabelElement(.text(LabelText("USB-C  /  1 m", size: 15, weight: .medium, family: .mono)), x: 154, y: 73),
            ])
        case .travel:
            rows = [
                (LabelText("FACE WASH", size: 30, weight: .bold, spacing: 1), 71),
                (LabelText("Gel limpiador facial", size: 19, spacing: 0.35), 43),
                (LabelText("100 mL / 3.4 fl oz", size: 17, weight: .medium, spacing: 0.3), 17),
            ]
        case .vichy:
            rows = [
                (LabelText("VICHY NORMADERM", size: 19, weight: .bold, spacing: 0.35), 72),
                (LabelText("Facial Cleanser", size: 22, spacing: 0.35), 45),
                (LabelText("100 mL / 3.4 fl oz", size: 17, weight: .medium, spacing: 0.3), 17),
            ]
        case .althea:
            rows = [
                (LabelText("DR. ALTHEA", size: 23, weight: .bold, spacing: 1.5), 72),
                (LabelText("147 Barrier Cream", size: 21, weight: .medium, spacing: 0.25), 44),
                (LabelText("Facial Moisturizer", size: 17, spacing: 0.25), 17),
            ]
        }
        // Original centers are in calibrated bottom-left CoreGraphics coordinates.
        var elements = rows.map { text, centerY in
            LabelElement(.text(text), x: 118 - 4, y: 96 - centerY - 3)
        }
        elements.append(LabelElement(.line, x: 28, y: 76, width: 18))
        elements.append(LabelElement(.line, x: 200, y: 76, width: 18))
        return LabelDocument(name: rawValue, elements: elements)
    }

    public static func calibration(size: CanvasSize) -> LabelDocument {
        let half = size.width / 2 - 10
        return LabelDocument(name: "Calibración", elements: [
            LabelElement(.line, x: 114, y: 10, width: half * 2 + 2),
            LabelElement(.line, x: 114, y: 86, width: half * 2 + 2),
            LabelElement(.line, x: 114 - half, y: 48, width: 2, height: 76),
            LabelElement(.line, x: 114 + half, y: 48, width: 2, height: 76),
            LabelElement(.line, x: 114, y: 48, width: 24),
            LabelElement(.line, x: 114, y: 48, width: 2, height: 24),
            LabelElement(.line, x: 114 - half + 10, y: 20, width: 8, height: 8),
        ])
    }
}
