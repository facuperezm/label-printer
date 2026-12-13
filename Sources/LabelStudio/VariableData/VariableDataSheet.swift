import AppKit
import LabelCore
import SwiftUI
import UniformTypeIdentifiers

struct VariableDataSheet: View {
    private let document: LabelDocument
    private let roll: RollProfile
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft: VariableDraft
    @ViewState private var highlighted: UUID?
    @ViewState private var anchor = NSView()
    @ViewState private var worker = VariableBatchWorker()
    @ViewState private var review: Review?
    @ViewState private var reviewProgress = Progress(totalUnitCount: 1)
    @ViewState private var activity: Activity?
    @ViewState private var exportTask: Task<Void, Never>?
    @ViewState private var confirmWarnings = false
    @ViewState private var fileError: String?

    private enum Activity {
        case choosing, reading, exporting(Progress)
    }

    private struct Review {
        let batch: VariableBatch
        let result: Result<[VariableRowIssue], Error>
    }

    init(document: LabelDocument, roll: RollProfile) {
        self.document = document
        self.roll = roll
        _draft = ViewState(initialValue: VariableDraft(document: document))
    }

    var body: some View {
        let config = VariableConfiguration(draft: draft, document: document, roll: roll)
        let current = review?.batch == config.batch ? review : nil
        let issues = try? current?.result.get()
        VStack(spacing: 0) {
            header.disabled(activity != nil)
            Divider()
            if draft.texts.isEmpty {
                ContentUnavailableView("No hay textos editables", systemImage: "textformat",
                                       description: Text("Agregá un texto o elegí una capa de texto visible y desbloqueada en el editor."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    VariableSourceControls(draft: $draft, highlighted: $highlighted, config: config,
                                           chooseFile: chooseFile, setDelimiter: changeDelimiter)
                        .frame(width: 346)
                    Divider()
                    VariableProofView(document: document, roll: roll, config: config,
                                      highlighted: highlighted, row: $draft.row, density: $draft.density)
                }
                .disabled(activity != nil)
            }
            Divider()
            HStack(spacing: 10) {
                status(config, current: current)
                    .font(.callout)
                Spacer(minLength: 4)
                if case .exporting = activity {
                    Button("Detener") { exportTask?.cancel() }
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button(draft.texts.isEmpty ? "Cerrar" : "Cancelar", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction).disabled(activity != nil)
                    if !draft.texts.isEmpty {
                        Button("Exportar PDF…", systemImage: "square.and.arrow.up") {
                            guard let issues else { return }
                            if issues.isEmpty { chooseDestination(config) }
                            else { confirmWarnings = true }
                        }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                        .disabled(issues == nil || config.density == nil || activity != nil)
                    }
                }
            }
            .padding(.horizontal, 20).frame(minHeight: 58)
        }
        .frame(width: 804, height: draft.texts.isEmpty ? 350 : 548)
        .background(VariablePanelAnchor(view: anchor).frame(width: 0, height: 0))
        .interactiveDismissDisabled(activity != nil)
        .onDisappear { exportTask?.cancel() }
        .onChange(of: config.row) { _, value in draft.row = value }
        .task(id: config.batch) { await check(config.batch) }
        .alert("Hay etiquetas con avisos", isPresented: $confirmWarnings) {
            Button("Volver a revisar", role: .cancel) {}
            Button("Exportar igual…") { chooseDestination(config) }
        } message: {
            Text(warningSummary(issues ?? []))
        }
        .alert("No se pudo completar la operación", isPresented: Binding(
            get: { fileError != nil }, set: { if !$0 { fileError = nil } }
        )) {
            Button("Aceptar") { fileError = nil }
        } message: {
            Text(fileError ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.stack.3d.up").font(.title).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Datos variables").font(.title2.bold())
                Text(document.displayName).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if !draft.texts.isEmpty {
                Picker("Origen de los datos", selection: $draft.source) {
                    Text("Archivo CSV").tag(VariableDraft.Source.csv)
                    Text("Numeración").tag(VariableDraft.Source.series)
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 15)
    }

    @ViewBuilder private func status(_ config: VariableConfiguration, current: Review?) -> some View {
        if case .exporting(let progress) = activity {
            progressLabel("Generando PDF…", progress: progress)
        } else if case .reading = activity {
            ProgressView().controlSize(.small)
            Text("Leyendo el archivo…")
        } else if let problem = config.batchError {
            warning(problem)
        } else if config.density == nil {
            warning(VariablePDFError.invalidDensity.localizedDescription)
        } else if let current {
            switch current.result {
            case .failure(let error): warning(error.localizedDescription)
            case .success(let issues) where !issues.isEmpty:
                warning(issues.count == 1 ? "1 fila con avisos" : "\(issues.count) filas con avisos")
                Button("Ver aviso") {
                    let next = issues.first { $0.row > config.row } ?? issues[0]
                    draft.row = next.row
                }
                .controlSize(.small).disabled(activity != nil || (issues.count == 1 && issues[0].row == config.row))
                .help("Ir a la próxima fila con avisos")
            case .success:
                let count = current.batch.data.rowCount
                Label(count == 1 ? "1 página lista" : "\(count) páginas listas", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
        } else if config.batch != nil {
            progressLabel("Revisando el lote…", progress: reviewProgress)
        } else if config.table != nil {
            Text("Asigná un valor a por lo menos un texto.").foregroundStyle(.secondary)
        } else if !draft.texts.isEmpty {
            Label("Una etiqueta por página de PDF", systemImage: "doc").foregroundStyle(.secondary)
        }
    }

    private func progressLabel(_ text: String, progress: Progress) -> some View {
        HStack(spacing: 10) {
            ProgressView(progress).progressViewStyle(.linear).labelsHidden().frame(width: 92)
            Text(text)
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .symbolRenderingMode(.multicolor).fixedSize(horizontal: false, vertical: true)
    }

    private func warningSummary(_ issues: [VariableRowIssue]) -> String {
        let rows = issues.prefix(5).map { String($0.row + 1) }.joined(separator: ", ")
        let detail = issues.count > 5 ? "Las primeras filas con avisos son \(rows)."
            : (issues.count == 1 ? "Revisá la fila \(rows)." : "Revisá las filas \(rows).")
        return "\(detail) Si seguís, todas las etiquetas se guardarán tal como aparecen en la vista previa."
    }

    private func check(_ batch: VariableBatch?) async {
        review = nil
        guard let batch else { return }
        let progress = Progress(totalUnitCount: Int64(batch.data.rowCount))
        reviewProgress = progress
        let result: Result<[VariableRowIssue], Error>
        do { result = .success(try await worker.review(batch, progress: progress)) }
        catch { result = .failure(error) }
        guard !Task.isCancelled else { return }
        review = Review(batch: batch, result: result)
    }

    private func chooseFile() {
        guard activity == nil, let window = panelWindow() else { return }
        activity = .choosing
        Task {
            defer { activity = nil }
            let panel = NSOpenPanel()
            panel.title = "Elegir archivo de datos"
            panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText]
            panel.allowsMultipleSelection = false
            panel.canChooseDirectories = false
            guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
            activity = .reading
            draft.file = nil
            let input = await worker.read(url, delimiter: draft.delimiter)
            draft.use(input, keepingAssignments: false)
        }
    }

    private func changeDelimiter(_ delimiter: VariableCSV.Delimiter) {
        guard activity == nil, draft.delimiter != delimiter else { return }
        draft.delimiter = delimiter
        guard let file = draft.file, let csv = file.csv else { return }
        activity = .reading
        draft.file = nil
        Task {
            defer { activity = nil }
            let input = await worker.parse(csv, name: file.name, delimiter: delimiter)
            draft.use(input, keepingAssignments: true)
        }
    }

    private func chooseDestination(_ config: VariableConfiguration) {
        guard activity == nil, let batch = config.batch, let density = config.density,
              let window = panelWindow() else { return }
        activity = .choosing
        exportTask = Task {
            defer { activity = nil; exportTask = nil }
            let panel = NSSavePanel()
            panel.title = "Exportar etiquetas"
            panel.allowedContentTypes = [.pdf]
            panel.isExtensionHidden = false
            let invalid = CharacterSet(charactersIn: "/:\\").union(.controlCharacters)
            let name = document.displayName.components(separatedBy: invalid).joined(separator: "-")
            panel.nameFieldStringValue = "\(name.prefix(64)) - Etiquetas.pdf"
            guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
            let progress = Progress(totalUnitCount: Int64(batch.data.rowCount))
            activity = .exporting(progress)
            do {
                try await worker.save(batch, density: density, to: url, progress: progress)
                dismiss()
            } catch is CancellationError {
                return
            } catch {
                fileError = error.localizedDescription
            }
        }
    }

    private func panelWindow() -> NSWindow? {
        guard let window = anchor.window else {
            fileError = "Cerrá la hoja y volvé a abrirla para elegir un archivo."
            return nil
        }
        return window
    }
}

private struct VariablePanelAnchor: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

extension View {
    func variableDataSheet(isPresented: Binding<Bool>, document: LabelDocument, roll: RollProfile) -> some View {
        sheet(isPresented: isPresented) { VariableDataSheet(document: document, roll: roll) }
    }
}
