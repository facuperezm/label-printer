import Foundation
import LabelCore

struct VariableDraft {
    enum Source { case csv, series }

    let texts: [LabelElement]
    var source = Source.csv {
        didSet { if source != oldValue { row = 0 } }
    }
    var file: VariableInputFile?
    var delimiter = VariableCSV.Delimiter.automatic
    var start = "1"
    var count = "10"
    var prefix = ""
    var digits = 3
    var density = "8"
    var row = 0
    // nil until the first valid parse. An empty dictionary can be a deliberate reset.
    private var csvAssignments: [UUID: String]?
    private var seriesAssignments: [UUID: String] = [:]

    init(document: LabelDocument) {
        texts = document.elements.filter {
            if $0.isEditable, case .text = $0.content { return true }
            return false
        }
        if texts.count == 1 { seriesAssignments[texts[0].id] = VariableDataTable.numberColumn }
    }

    var assignments: [UUID: String] {
        get {
            if source == .series { return seriesAssignments }
            guard case .success = file?.result else { return [:] }
            return csvAssignments ?? [:]
        }
        set {
            if source == .csv { csvAssignments = newValue }
            else { seriesAssignments = newValue }
        }
    }

    mutating func use(_ input: VariableInputFile, keepingAssignments: Bool) {
        file = input
        row = 0
        if !keepingAssignments { csvAssignments = nil }
        guard let table = try? input.result.get() else { return }
        if let stored = csvAssignments {
            csvAssignments = stored.filter { table.columns.contains($0.value) }
        } else if texts.count == 1, table.columns.count == 1 {
            csvAssignments = [texts[0].id: table.columns[0]]
        } else {
            csvAssignments = [:]
        }
    }

    var table: Result<VariableDataTable, Error>? {
        if source == .csv { return file?.result }
        return Result {
            guard let first = Int(start.trimmingCharacters(in: .whitespaces)) else {
                throw VariableDataError.invalidStart
            }
            guard let amount = Int(count.trimmingCharacters(in: .whitespaces)) else {
                throw VariableDataError.invalidCount
            }
            return try VariableDataTable(start: first, count: amount, prefix: prefix, minimumDigits: digits)
        }
    }

    var dotsPerMillimeter: Double? {
        let decimal = density.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard decimal.utf8.allSatisfy({ $0 == 46 || (48...57).contains($0) }),
              let value = Double(decimal), VariablePDFSize.densityRange.contains(value) else { return nil }
        return value
    }
}

/// Resolve the same immutable batch for preview, preflight and the save panel.
struct VariableConfiguration {
    let table: VariableDataTable?
    let sourceError: String?
    let batch: VariableBatch?
    let batchError: String?
    let row: Int
    let density: Double?
    let size: VariablePDFSize?

    init(draft: VariableDraft, document: LabelDocument, roll: RollProfile) {
        density = draft.dotsPerMillimeter
        size = density.flatMap { try? VariablePDFSize(canvas: roll.size, dotsPerMillimeter: $0) }
        let source = draft.table
        table = try? source?.get()
        if case .failure(let error) = source { sourceError = error.localizedDescription }
        else { sourceError = nil }
        row = min(draft.row, max(0, (table?.rowCount ?? 1) - 1))
        if let table, !draft.assignments.isEmpty {
            do {
                batch = try VariableBatch(document: document, roll: roll, data: table, assignments: draft.assignments)
                batchError = nil
            } catch {
                batch = nil
                batchError = error.localizedDescription
            }
        } else {
            batch = nil
            batchError = nil
        }
    }
}

struct VariableInputFile: Sendable {
    let name: String
    let csv: VariableCSV?
    let result: Result<VariableDataTable, Error>
}

/// Keep file access and full passes off the main actor. The current row has
/// its own renderer so navigation remains responsive during preflight.
actor VariableBatchWorker {
    func read(_ url: URL, delimiter: VariableCSV.Delimiter) -> VariableInputFile {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            return parse(try VariableCSV(contentsOf: url), name: url.lastPathComponent, delimiter: delimiter)
        } catch {
            return VariableInputFile(name: url.lastPathComponent, csv: nil, result: .failure(error))
        }
    }

    func parse(_ csv: VariableCSV, name: String, delimiter: VariableCSV.Delimiter) -> VariableInputFile {
        VariableInputFile(name: name, csv: csv, result: Result { try csv.table(delimiter: delimiter) })
    }

    func review(_ batch: VariableBatch, progress: Progress) throws -> [VariableRowIssue] {
        try batch.review { progress.completedUnitCount = Int64($0) }
    }

    func save(_ batch: VariableBatch, density: Double, to url: URL, progress: Progress) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try batch.exportPDF(to: url, dotsPerMillimeter: density) { progress.completedUnitCount = Int64($0) }
    }
}
