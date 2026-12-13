import LabelCore
import SwiftUI

struct DirectPrintSheet: View {
    let bitmap: MonochromeBitmap
    let name: String

    private struct Input: Equatable, Sendable {
        let bitmap: MonochromeBitmap
        let orientation: ThermalOrientation
    }

    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft = DirectPrintDraft()
    @ViewState private var previewInput: Input?
    @ViewState private var preview: DirectPrintLabel?
    @ViewState private var renderError: String?
    @ViewState private var encodingError: String?
    @ViewState private var preparing = false
    @ViewState private var session: DirectPrintSession?
    @ViewState private var checked = false

    private var busy: Bool { session?.phase.busy == true }
    private var input: Input { Input(bitmap: bitmap, orientation: draft.orientation) }

    var body: some View {
        let current = session?.job.label ?? (previewInput == input ? preview : nil)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "printer").font(.title).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Impresión térmica directa").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(name).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).help(name)
                }
                Spacer()
                Label("1 copia", systemImage: "doc").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20).padding(.vertical, 15)
            Divider()
            HStack(spacing: 0) {
                proof(current)
                Divider()
                ScrollView {
                    Group {
                        if let session {
                            DirectPrintReview(session: session)
                        } else {
                            DirectPrintConfiguration(draft: $draft).disabled(preparing)
                        }
                    }
                    .padding(20)
                }
                .id(session == nil)
                .frame(width: 414)
            }
            Divider()
            footer(current).padding(.horizontal, 20).padding(.vertical, 15)
        }
        .frame(width: 746, height: 564)
        .interactiveDismissDisabled(busy)
        .onExitCommand { close() }
        .onDisappear { session?.cancel() }
        .onChange(of: draft) { encodingError = nil }
        .task(id: input) { await render(input) }
    }

    private func proof(_ label: DirectPrintLabel?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Vista previa").font(.headline).accessibilityAddTraits(.isHeader)
            ZStack {
                if let label {
                    Image(label.image, scale: 1, label: Text("Vista previa de \(name)"))
                        .interpolation(.none).resizable().scaledToFit()
                        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
                        .padding(8)
                } else if let renderError {
                    Label(renderError, systemImage: "exclamationmark.triangle")
                } else {
                    ProgressView().accessibilityLabel("Preparando la vista previa")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let label {
                let w = label.image.width, h = label.image.height
                Text("\(w) × \(h) puntos").font(.headline).monospacedDigit()
                if case .tspl(let resolution) = session?.job.format ?? draft.format {
                    let scale = Double(resolution.dotsPerMillimeter)
                    let digits = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...3)).rounded(rule: .up)
                    Text("\(Double(w) / scale, format: digits) × \(Double(h) / scale, format: digits) mm")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
            }
            if session == nil {
                Picker("Giro", selection: $draft.orientation) {
                    ForEach(ThermalOrientation.allCases, id: \.self) { Text($0.directTitle).tag($0) }
                }
                .disabled(preparing)
            } else if let label {
                Text(label.orientation.directTitle).foregroundStyle(.secondary)
            }
            Text("Cada píxel corresponde a un punto del cabezal. Verificá el ancho imprimible y el rollo.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder private func footer(_ label: DirectPrintLabel?) -> some View {
        if let session {
            if session.phase == .review {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("Verifiqué en el manual que esta impresora acepta el lenguaje y la conexión elegidos.", isOn: $checked)
                        .toggleStyle(.checkbox)
                    HStack {
                        Button("Volver") {
                            checked = false
                            self.session = nil
                        }
                        Spacer()
                        cancelButton
                        Button("Enviar 1 copia", systemImage: "paperplane.fill") {
                            session.send(compatibilityChecked: checked)
                        }
                        .disabled(!checked).buttonStyle(.borderedProminent)
                    }
                }
            } else if session.phase.busy {
                HStack {
                    Text("Cancelar no recupera los datos que ya salieron de la Mac.")
                        .foregroundStyle(.secondary).font(.callout)
                    Spacer()
                    Button("Cancelar envío") { session.cancel() }
                }
            } else {
                HStack {
                    Text("La app no reintenta el envío.").foregroundStyle(.secondary).font(.callout)
                    Spacer()
                    Button("Cerrar") { close() }.keyboardShortcut(.defaultAction)
                }
            }
        } else {
            let message = renderError ?? encodingError ?? draft.guidance
            VStack(alignment: .leading, spacing: 12) {
                if let issue = encodingError ?? renderError {
                    Label(issue, systemImage: "exclamationmark.triangle")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                        .onAppear { AccessibilityNotification.Announcement(issue).post() }
                }
                HStack(spacing: 12) {
                    if preparing {
                        ProgressView().controlSize(.small).accessibilityLabel("Preparando los datos")
                    } else if renderError == nil && encodingError == nil {
                        Text(message ?? "Vas a revisar el destino antes de enviar. Estos datos no se guardan.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    cancelButton
                    Button("Revisar envío") {
                        if let label { review(label) }
                    }
                    .keyboardShortcut(.defaultAction).disabled(message != nil || label == nil || preparing)
                }
            }
        }
    }

    private var cancelButton: some View {
        Button("Cancelar", role: .cancel) { close() }.keyboardShortcut(.cancelAction)
    }

    private func close() {
        guard !busy else { return }
        dismiss()
    }

    private func render(_ source: Input) async {
        renderError = nil
        do {
            let label = try await Task.detached(priority: .userInitiated) {
                try DirectPrintLabel(bitmap: source.bitmap, orientation: source.orientation)
            }.value
            guard !Task.isCancelled else { return }
            preview = label
            previewInput = source
        } catch {
            guard !Task.isCancelled else { return }
            preview = nil
            previewInput = nil
            renderError = error.localizedDescription
        }
    }

    private func review(_ label: DirectPrintLabel) {
        guard session == nil, !preparing, let format = draft.format, previewInput == input else { return }
        let settings = draft
        preparing = true
        checked = false
        Task { @MainActor in
            defer { preparing = false }
            do {
                let destination = try settings.destination()
                let job = try await Task.detached(priority: .userInitiated) {
                    try DirectPrintJob(label: label, format: format, destination: destination)
                }.value
                guard settings == draft else { return }
                session = DirectPrintSession(job: job)
            } catch {
                // El raster puede rechazar secuencias de control ESC/POS. Conservar el motivo.
                encodingError = error.localizedDescription
            }
        }
    }
}

private extension ThermalOrientation {
    var directTitle: String {
        switch self {
        case .original: "Sin giro"
        case .clockwise: "90° a la derecha"
        case .upsideDown: "180°"
        case .counterclockwise: "90° a la izquierda"
        }
    }
}
