import Foundation

public enum VariableWarning: Equatable, Sendable {
    case blank, emptyValue, clipped, overlappingText, touchesRule, touchesImage

    public var message: String {
        switch self {
        case .blank: "La etiqueta está en blanco."
        case .emptyValue: "Hay un texto asignado sin datos."
        case .clipped: "Parte del diseño queda fuera de la etiqueta."
        case .overlappingText: "Hay textos superpuestos."
        case .touchesRule: "Hay texto superpuesto con una línea."
        case .touchesImage: "Hay texto sobre el área de una imagen."
        }
    }
}

public struct VariablePreview: Sendable {
    public let document: LabelDocument
    public let label: RenderedLabel
    public let warnings: [VariableWarning]

    init(label: RenderedLabel, document: LabelDocument, emptyValue: Bool) {
        self.document = document
        self.label = label
        var issues: [VariableWarning] = []
        if label.bitmap.isBlank { issues.append(.blank) }
        else if emptyValue { issues.append(.emptyValue) }
        if !label.clipped.isEmpty { issues.append(.clipped) }
        if label.overlappingText { issues.append(.overlappingText) }
        if label.touchesRule { issues.append(.touchesRule) }
        // The editor already checks text/text and text/rule intersections.
        // Include the full image frame, even when part of the asset is transparent.
        let images = document.elements.compactMap { element -> CGRect? in
            guard case .image = element.content else { return nil }
            return label.bounds[element.id]
        }
        if !images.isEmpty, document.elements.contains(where: { element in
            guard case .text = element.content, let bounds = label.bounds[element.id] else { return false }
            return images.contains(where: { $0.intersects(bounds) })
        }) {
            issues.append(.touchesImage)
        }
        warnings = issues
    }
}

public struct VariableRowIssue: Sendable, Equatable {
    public let row: Int
    public let warnings: [VariableWarning]
}

extension VariableBatch {
    /// Retain issues, never the bitmaps for the rest of the batch.
    public func review(progress: (Int) -> Void = { _ in }) throws -> [VariableRowIssue] {
        var issues: [VariableRowIssue] = []
        try forEachPreview(progress: progress) { row, preview in
            if !preview.warnings.isEmpty {
                issues.append(VariableRowIssue(row: row, warnings: preview.warnings))
            }
        }
        return issues
    }

    func forEachPreview(progress: (Int) -> Void, body: (Int, VariablePreview) throws -> Void) throws {
        for row in 0..<data.rowCount {
            try Task.checkCancellation()
            try autoreleasepool {
                let preview = try preview(at: row)
                try Task.checkCancellation()
                try body(row, preview)
            }
            progress(row + 1)
        }
        try Task.checkCancellation()
    }
}
