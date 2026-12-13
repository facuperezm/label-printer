import Foundation
import Observation

@MainActor @Observable
public final class StudioSession {
    public let store: LibraryStore
    public let queue: PrintQueue
    public let templates = Dictionary(uniqueKeysWithValues: LabelTemplate.allCases.map { ($0, $0.document) })

    public private(set) var library = StudioLibrary()
    public private(set) var history: [PrintRecord] = []
    public private(set) var needsSave = false
    public private(set) var storageIssue: String?
    public var message: String?
    public var selectedID: UUID?
    public var copies = 1

    private var undoStack: [LabelDocument] = []
    private var redoStack: [LabelDocument] = []
    @ObservationIgnored private var group: String?
    @ObservationIgnored private var changedAt: TimeInterval = 0
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var canSaveLibrary = true
    @ObservationIgnored private var canSaveHistory = true

    public init(store: LibraryStore = LibraryStore(), queue: PrintQueue = PrintQueue()) {
        self.store = store
        self.queue = queue
        do { library = try store.loadLibrary() }
        catch {
            canSaveLibrary = false
            storageIssue = "La biblioteca quedó en modo de solo lectura. " + error.localizedDescription
        }
        do { history = try store.loadHistory() }
        catch {
            canSaveHistory = false
            message = "No se guardarán cambios en el historial. " + error.localizedDescription
        }
    }

    public var printer: PrinterProfile { library.printer }
    public var roll: RollProfile { printer.roll }
    public var isTemplate: Bool {
        if case .template = library.selection { return true }
        return false
    }
    public var document: LabelDocument {
        switch library.selection {
        case .template(let template): templates[template] ?? template.document
        case .saved(let id): library.designs.first { $0.id == id } ?? LabelTemplate.travel.document
        }
    }
    public var selected: LabelElement? { document.elements.first { $0.id == selectedID } }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var canEdit: Bool { canSaveLibrary }
    public var canEditSelected: Bool { canEdit && selected?.isEditable == true }
    public var needsPaperCheck: Bool {
        guard !printer.isSystem else { return false }
        return history.first { $0.printer == printer.ble.deviceName }?.result.needsPaperCheck ?? false
    }

    public func selectPrinter(_ id: UUID?) {
        guard canEdit, !queue.busy else { return }
        var draft = library
        if let id {
            guard draft.printers.contains(where: { $0.id == id }) else { return }
            draft.activePrinterID = id
        } else {
            draft.selectSystemPrinter()
        }
        draft.restoreSystemSize()
        applyPrinters(from: draft)
    }

    public func select(_ selection: DesignSelection) {
        guard selection != library.selection else { return }
        if case .saved(let id) = selection, !library.designs.contains(where: { $0.id == id }) { return }
        library.selection = selection
        library.restoreSystemSize()
        resetEditor()
        scheduleSave()
    }

    public func create() {
        guard canEdit else { return }
        let size = min(128, roll.size.width / 5, max(8, roll.size.height / 4))
        let text = LabelElement(.text(LabelText("Tu texto", size: size, weight: .bold)))
        library.save(LabelDocument(name: library.uniqueName("Sin título"), elements: [text]))
        resetEditor()
        selectedID = text.id
        save()
    }

    public func duplicate(_ source: LabelDocument) {
        guard canEdit else { return }
        let name = library.uniqueName(source.name + " · copia")
        if printer.isSystem { library.useSystemSize(library.paper(for: source.id).size) }
        library.save(source.duplicate(named: name))
        resetEditor()
        save()
    }

    /// Always open a new copy. A portable design cannot replace a local printer or overwrite another design.
    public func openDesign(_ file: LabelFile) {
        guard canEdit, !queue.busy else { return }
        if roll.size != file.canvas {
            library.useSystemSize(file.canvas)
            queue.clearStatus()
        }
        library.save(file.document.duplicate(named: library.uniqueName(file.document.name)))
        resetEditor()
        save()
    }

    public func delete(_ id: UUID) {
        guard canEdit else { return }
        if library.selection == .saved(id) { resetEditor() }
        library.remove(id)
        save()
    }

    public func rename(_ name: String) {
        change(group: "name") { $0.name = name }
    }

    public func update(_ element: LabelElement, group: String? = nil) {
        guard element.isEditable, let index = document.elements.firstIndex(where: { $0.id == element.id }),
              document.elements[index].isEditable else { return }
        change(group: group.map { element.id.uuidString + $0 }) { $0.elements[index] = element }
    }

    public func toggleVisibility(_ id: UUID) {
        guard let index = document.elements.firstIndex(where: { $0.id == id }) else { return }
        change { $0.elements[index].isHidden.toggle() }
    }

    public func toggleLock(_ id: UUID) {
        guard let index = document.elements.firstIndex(where: { $0.id == id }) else { return }
        change { $0.elements[index].isLocked.toggle() }
    }

    public func addCode(_ element: LabelElement) {
        guard canEdit else { return }
        // The white quiet zone belongs to the symbol and needs to stay unobstructed.
        change { $0.elements.append(element) }
        selectedID = element.id
    }

    public func add(_ element: LabelElement) {
        guard canEdit else { return }
        change { doc in
            if case .image = element.content { doc.elements.insert(element, at: 0) }
            else { doc.elements.append(element) }
        }
        selectedID = element.id
    }

    public func duplicateElement() {
        guard canEdit, var element = selected else { return }
        element.id = UUID()
        element.isHidden = false
        element.isLocked = false
        element = EditorLayout(roll: roll).translated(element, dx: 6, dy: 6)
        change { $0.elements.append(element) }
        selectedID = element.id
    }

    public func deleteSelected() {
        guard canEditSelected, let selectedID else { return }
        change { $0.elements.removeAll { $0.id == selectedID } }
        self.selectedID = nil
    }

    public func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(document)
        restore(previous)
    }

    public func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(document)
        restore(next)
    }

    public func applyPrinters(from draft: StudioLibrary) {
        guard canEdit, !queue.busy, draft.isValid else { return }
        if printer.id != draft.printer.id || printer.ble != draft.printer.ble
            || queue.deviceName != draft.printer.ble.deviceName { queue.clearStatus() }
        library.printers = draft.printers
        library.activePrinterID = draft.activePrinterID
        library.rememberSystemSize()
        copies = 1
        save()
    }

    public func save() {
        pendingSave?.cancel()
        pendingSave = nil
        guard canSaveLibrary else { return }
        do {
            try store.saveLibrary(library)
            storageIssue = nil
            needsSave = false
        } catch {
            storageIssue = "No se guardaron los cambios. " + error.localizedDescription
            needsSave = true
        }
    }

    public func send(_ output: RenderedLabel, name: String, profile: PrinterProfile, count: Int) {
        guard !output.bitmap.isBlank, !queue.busy else { return }
        guard profile.ble.isValid, output.bitmap.size.supportsL11, profile.roll.size == output.bitmap.size else {
            message = "Para enviar por L11 elegí una impresora compatible y un rollo de 96 puntos."
            return
        }
        let preview = library.hidePrintPreviews == true ? nil : try? output.bitmap.png()
        if needsSave { save() }
        let job = L11Job(bitmap: output.bitmap)
        let record = { (number: Int, result: PrintResult) in
            PrintRecord(name: name, printer: profile.ble.deviceName, roll: profile.roll.name,
                        copy: number, copies: count, preview: preview, result: result)
        }
        let started = queue.print(job, name: name, copies: count, settings: profile.ble) { [weak self] number in
            guard let self else { return }
            // Only a process exit before completion leaves this record on disk.
            // It is a warning for the operator, never a job to resume.
            let unknown = PrintResult(phase: .interrupted,
                detail: "La app se cerró antes de registrar el resultado. Revisá el papel antes de volver a imprimir.",
                sent: 0, total: job.byteCount, recoveryCount: nil)
            persistHistory([record(number, unknown)] + history)
        } onResult: { [weak self] number, result in
            guard let self else { return }
            history.insert(record(number, result), at: 0)
            persistHistory(history)
        }
        if started { copies = 1 }
        else { message = "Revisá la cantidad de copias y los parámetros de Bluetooth." }
    }

    private func persistHistory(_ records: [PrintRecord]) {
        guard canSaveHistory else { return }
        do { try store.saveHistory(records) }
        catch { message = "No se guardó el historial. " + error.localizedDescription }
    }

    public func setPreviewStorage(_ enabled: Bool) {
        guard canEdit else { return }
        library.hidePrintPreviews = !enabled
        save()
    }

    public func clearHistory() {
        guard canSaveHistory, !queue.busy else { return }
        do {
            try store.saveHistory([])
            history = []
            queue.clearStatus()
        } catch { message = "No se pudo borrar el historial. " + error.localizedDescription }
    }

    private func resetEditor() {
        selectedID = nil
        copies = 1
        group = nil
        undoStack.removeAll()
        redoStack.removeAll()
    }

    private func restore(_ doc: LabelDocument) {
        library.save(doc)
        if selected == nil { selectedID = nil }
        group = nil
        scheduleSave()
    }

    private func change(group key: String? = nil, _ edit: (inout LabelDocument) -> Void) {
        guard canEdit else { return }
        let original = document
        var changed = original
        edit(&changed)
        guard changed != original else { return }
        var before = original
        if isTemplate {
            before = original.duplicate(named: library.uniqueName(original.name))
            changed.id = before.id
            if changed.name == original.name { changed.name = before.name }
        }
        let now = ProcessInfo.processInfo.systemUptime
        if key == nil || group != key || now - changedAt > 0.7 {
            undoStack.append(before)
            if undoStack.count > 80 { undoStack.removeFirst() }
        }
        changedAt = now
        group = key
        redoStack.removeAll()
        library.save(changed)
        scheduleSave()
    }

    private func scheduleSave() {
        guard canSaveLibrary else { return }
        needsSave = true
        pendingSave?.cancel()
        pendingSave = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }
}

extension StudioSession {
    public enum LayerOrder: CaseIterable, Sendable {
        case front, forward, backward, back

        fileprivate func destination(from index: Int, count: Int) -> Int {
            switch self {
            case .front: count - 1
            case .forward: min(index + 1, count - 1)
            case .backward: max(index - 1, 0)
            case .back: 0
            }
        }
    }

    public func alignSelected(_ alignment: EditorAlignment) {
        guard canEditSelected, let selected else { return }
        update(EditorLayout(roll: roll).aligned(selected, to: alignment))
    }

    public func canReorderSelected(_ order: LayerOrder) -> Bool {
        guard canEditSelected, let index = document.elements.firstIndex(where: { $0.id == selectedID }) else { return false }
        return order.destination(from: index, count: document.elements.count) != index
    }

    /// El renderizador pinta en orden de almacenamiento. La última capa queda al frente.
    public func reorderSelected(_ order: LayerOrder) {
        guard canEditSelected, let index = document.elements.firstIndex(where: { $0.id == selectedID }) else { return }
        let destination = order.destination(from: index, count: document.elements.count)
        guard destination != index else { return }
        change { document in
            let element = document.elements.remove(at: index)
            document.elements.insert(element, at: destination)
        }
    }
}
