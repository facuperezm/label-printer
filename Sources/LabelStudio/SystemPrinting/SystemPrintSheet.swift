import AppKit
import LabelCore
import SwiftUI

struct SystemPrintSheet: View {
    private let bitmap: MonochromeBitmap
    private let image: CGImage?
    private let name: String
    private let copies: Int
    private let onResult: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft: SystemPrintDraft
    @ViewState private var anchor = NSView()
    @ViewState private var detail = false
    @ViewState private var busy = false
    @ViewState private var notice: String?

    init(bitmap: MonochromeBitmap, name: String, copies: Int, onResult: @escaping (String) -> Void) {
        self.bitmap = bitmap
        image = bitmap.isBlank ? nil : try? bitmap.image()
        self.name = name
        self.copies = max(1, copies)
        self.onResult = onResult
        _draft = ViewState(initialValue: SystemPrintDraft(canvas: bitmap.size, settings: .load(for: bitmap.size)))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "printer").font(.title).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Imprimir con macOS").font(.title2.bold())
                    Text(name).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Restablecer", systemImage: "arrow.counterclockwise") {
                    draft = SystemPrintDraft(canvas: bitmap.size)
                    detail = false
                    notice = nil
                }
                .controlSize(.small)
                .help("Volver a 8 puntos por milímetro y centrar la etiqueta")
            }
            .padding(.horizontal, 20).padding(.vertical, 15)
            Divider()
            HStack(spacing: 0) {
                preview
                Divider()
                ViewThatFits(in: .vertical) {
                    controls.fixedSize(horizontal: false, vertical: true)
                    ScrollView { controls }
                }
                .frame(width: 330)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            Divider()
            footer
        }
        .frame(width: 756, height: 510)
        .background(PanelAnchor(view: anchor).frame(width: 1, height: 1).allowsHitTesting(false).accessibilityHidden(true))
        .disabled(busy)
        .interactiveDismissDisabled(busy)
        .onChange(of: draft.settings) { notice = nil }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Vista previa").font(.headline)
                Spacer()
                Text("\(bitmap.size.width) × \(bitmap.size.height) px")
                    .monospacedDigit().foregroundStyle(.secondary)
                Button(detail ? "Ver la etiqueta completa" : "Ampliar detalle",
                       systemImage: detail ? "minus.magnifyingglass" : "plus.magnifyingglass") {
                    detail.toggle()
                }
                .labelStyle(.iconOnly).controlSize(.small)
                .help(detail ? "Ver la etiqueta completa" : "Ampliar detalle")
                .disabled(image == nil || !draft.validSize)
            }
            if let image, draft.validSize {
                SystemPrintPreview(image: image, settings: draft.settings, detail: detail)
            } else {
                ContentUnavailableView(image == nil ? "Etiqueta en blanco" : "Revisá las medidas",
                                       systemImage: "rectangle.dashed")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Label("PDF a tamaño real, sin márgenes adicionales.", systemImage: "doc")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            sizeControls
            Divider().padding(.vertical, 2)
            placementControls
        }
        .padding(20)
    }

    @ViewBuilder private var sizeControls: some View {
        Text("Tamaño de la etiqueta").font(.headline)
        HStack(spacing: 14) {
            measure("Ancho (mm)", .width)
            measure("Alto (mm)", .height)
        }
        Toggle("Mantener proporción", isOn: Binding(get: { draft.settings.keepsProportions },
                                                   set: { draft.keepProportions($0) }))
        .toggleStyle(.checkbox)
        if draft.settings.keepsProportions {
            HStack {
                Text("Densidad")
                Spacer()
                number("Densidad en puntos por milímetro", .density).frame(width: 72)
                Text("puntos/mm").foregroundStyle(.secondary)
            }
        } else {
            Label("El diseño se estira para ocupar las dos medidas.", systemImage: "arrow.up.left.and.arrow.down.right")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var placementControls: some View {
        Text("Posición en el papel").font(.headline)
        Picker("Posición en el papel", selection: Binding(get: { draft.settings.position },
                                                        set: { draft.place($0) })) {
            Text("Centrada").tag(SystemPrintSettings.Position.centered)
            Text("Arriba a la izquierda").tag(SystemPrintSettings.Position.topLeft)
        }
        .pickerStyle(.segmented).labelsHidden()
        if draft.settings.position == .topLeft {
            HStack(spacing: 14) {
                measure("Izquierda (mm)", .left)
                measure("Arriba (mm)", .top)
            }
            Text("Desde el borde del papel, respetando el margen mínimo de la impresora.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            Text("La etiqueta se centra en el área imprimible del papel que elijas.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func measure(_ title: String, _ field: SystemPrintDraft.Field) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            number(title, field)
        }
    }

    private func number(_ title: String, _ field: SystemPrintDraft.Field) -> some View {
        TextField(title, text: Binding(get: { draft.text(field) }, set: { draft.edit(field, $0) }))
            .textFieldStyle(.roundedBorder).monospacedDigit().accessibilityLabel(title)
    }

    private var issue: String? {
        if image == nil { return bitmap.isBlank ? SystemPrintError.blank.errorDescription : BitmapError.renderFailed.errorDescription }
        if !draft.validSize { return SystemPrintError.invalidSize.errorDescription }
        if !draft.validMargins { return SystemPrintError.invalidMargins.errorDescription }
        return notice
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let issue {
                Label(issue, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("En el panel elegí la impresora, el papel y las copias. Usá una página por hoja al 100 %.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button("Exportar PDF…", systemImage: "square.and.arrow.up") { perform(export: true) }
                    .disabled(image == nil || !draft.validSize)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                if copies > 1 {
                    Text("\(copies) copias").font(.callout).monospacedDigit().foregroundStyle(.secondary)
                        .help("Podés cambiar la cantidad en el panel de impresión")
                }
                Button("Cancelar", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Imprimir…", systemImage: "printer.fill") { perform(export: false) }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(image == nil || !draft.validSize || !draft.validMargins)
                    .help(copies == 1 ? "Abrir el panel con una copia" : "Abrir el panel con \(copies) copias")
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 15)
    }

    private func perform(export: Bool) {
        guard !busy, draft.validSize, export || draft.validMargins else { return }
        guard let window = anchor.window else {
            notice = "No se pudo abrir el panel. Cerrá esta ventana y volvé a intentarlo."
            return
        }
        let settings = draft.settings
        notice = nil
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let label = try SystemPrintLabel(bitmap: bitmap, settings: settings)
                let outcome: SystemPrintOutcome
                if export {
                    outcome = try await SystemPrintService.exportPDF(label, name: name, on: window)
                } else {
                    outcome = try await SystemPrintService.printLabel(label, copies: copies, on: window)
                }
                if let result = outcome.result {
                    settings.save(for: bitmap.size)
                    dismiss()
                    onResult(result)
                } else if outcome == .stopped {
                    notice = "La operación se canceló o no se completó. Revisá la cola de impresión antes de volver a intentar."
                }
            } catch { notice = error.localizedDescription }
        }
    }
}

/// Vincula los paneles a esta hoja aunque exista otra ventana activa.
private struct PanelAnchor: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
