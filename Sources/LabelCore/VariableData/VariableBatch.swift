import Foundation

/// Immutable text values. A series is generated only for the row being rendered.
public struct VariableDataTable: Equatable, Sendable {
    public static let maxRows = 5_000
    public static let numberColumn = "Número"
    public static let digitRange = 1...19
    public static let maxPrefixBytes = 128
    public let columns: [String]
    public let rowCount: Int
    private let source: Source

    private enum Source: Equatable, Sendable {
        case csv([[String]])
        case series(start: Int, prefix: String, minimumDigits: Int)
    }

    init(columns: [String], rows: [[String]]) {
        self.columns = columns
        rowCount = rows.count
        source = .csv(rows)
    }

    public init(start: Int, count: Int, prefix: String = "", minimumDigits: Int = 1) throws {
        guard start >= 0 else { throw VariableDataError.invalidStart }
        guard (1...Self.maxRows).contains(count) else { throw VariableDataError.invalidCount }
        guard !start.addingReportingOverflow(count - 1).overflow else { throw VariableDataError.numberOverflow }
        guard Self.digitRange.contains(minimumDigits) else { throw VariableDataError.invalidDigits }
        guard prefix.utf8.count <= Self.maxPrefixBytes else { throw VariableDataError.prefixTooLong }
        columns = [Self.numberColumn]
        rowCount = count
        source = .series(start: start, prefix: prefix, minimumDigits: minimumDigits)
    }

    /// Row indices are zero-based, excluding the CSV header.
    public func values(at row: Int) throws -> [String] {
        guard (0..<rowCount).contains(row) else { throw VariableDataError.invalidRow }
        switch source {
        case .csv(let rows): return rows[row]
        case .series(let start, let prefix, let minimumDigits):
            let digits = String(start + row)
            return [prefix + String(repeating: "0", count: max(0, minimumDigits - digits.count)) + digits]
        }
    }
}

public struct VariableBatch: Equatable, Sendable {
    /// In addition to the row limit, cap the work per full pass on large canvases.
    public static let pixelBudget = 256 * 1_024 * 1_024
    public let roll: RollProfile
    public let data: VariableDataTable
    private let template: LabelDocument
    private let replacements: [Int: Int]

    /// Keys are stable text element IDs. Several elements can use the same column.
    public init(document: LabelDocument, roll: RollProfile, data: VariableDataTable,
                assignments: [UUID: String]) throws {
        guard !assignments.isEmpty else { throw VariableDataError.noAssignments }
        let limit = Self.pixelBudget / roll.size.pixelCount
        guard data.rowCount <= limit else { throw VariableDataError.tooManyPixels(maxRows: limit) }
        var targets: [Int: Int] = [:]
        var remaining = assignments
        var seen = Set<UUID>()
        for (index, element) in document.elements.enumerated() {
            guard seen.insert(element.id).inserted else { throw VariableDataError.invalidTarget }
            guard let name = remaining.removeValue(forKey: element.id) else { continue }
            guard element.isEditable, case .text = element.content else { throw VariableDataError.invalidTarget }
            guard let column = data.columns.firstIndex(of: name) else { throw VariableDataError.invalidColumn }
            targets[index] = column
        }
        guard remaining.isEmpty else { throw VariableDataError.invalidTarget }
        self.roll = roll
        self.data = data
        template = document
        replacements = targets
    }

    public func document(at row: Int) throws -> LabelDocument {
        let values = try data.values(at: row)
        var copy = template
        for (index, column) in replacements {
            guard case .text(var style) = copy.elements[index].content else { throw VariableDataError.invalidTarget }
            // LabelRenderer draws one CTLine. Keep the original CSV value intact in the table.
            let value = values[column]
            style.value = value.contains(where: { $0.isNewline || $0 == "\t" })
                ? String(value.map { $0.isNewline || $0 == "\t" ? " " : $0 })
                : value
            copy.elements[index].content = .text(style)
        }
        return copy
    }

    public func preview(at row: Int) throws -> VariablePreview {
        let copy = try document(at: row)
        let label = try LabelRenderer.render(copy, roll: roll)
        let emptyValue = replacements.keys.contains { label.bounds[copy.elements[$0].id] == nil }
        return VariablePreview(label: label, document: copy, emptyValue: emptyValue)
    }
}

public enum VariableDataError: LocalizedError, Equatable {
    case invalidStart, invalidCount, numberOverflow, invalidDigits, prefixTooLong
    case noAssignments, invalidTarget, invalidColumn, invalidRow, tooManyPixels(maxRows: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidStart: "Ingresá un número inicial entero, mayor o igual a cero."
        case .invalidCount: "Ingresá una cantidad de 1 a \(VariableDataTable.maxRows) etiquetas."
        case .numberOverflow: "El último número es demasiado grande. Reducí el inicio o la cantidad."
        case .invalidDigits: "Elegí entre 1 y 19 dígitos para completar con ceros."
        case .prefixTooLong: "Acortá el prefijo a \(VariableDataTable.maxPrefixBytes) bytes como máximo."
        case .noAssignments: "Asigná un valor a por lo menos un texto del diseño."
        case .invalidTarget: "Asigná cada valor a un texto visible y desbloqueado del diseño."
        case .invalidColumn: "La columna elegida ya no existe. Volvé a asignarla."
        case .invalidRow: "La fila elegida está fuera del lote."
        case .tooManyPixels(let maxRows):
            "Para este tamaño de etiqueta, dividí el lote en grupos de hasta \(maxRows) filas."
        }
    }
}
