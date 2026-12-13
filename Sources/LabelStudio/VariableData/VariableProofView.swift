import LabelCore
import SwiftUI

struct VariableProofView: View {
    let document: LabelDocument
    let roll: RollProfile
    let config: VariableConfiguration
    let highlighted: UUID?
    @Binding var row: Int
    @Binding var density: String
    @ViewState private var response: VariableProofResponse?
    @ViewState private var zoomed = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let input = VariableProofRequest(document: document, roll: roll, batch: config.batch,
                                         row: config.batch == nil ? 0 : config.row)
        let result = response?.request == input ? response?.result : nil
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(config.batch == nil ? "Diseño original" : "Vista previa").font(.headline)
                Spacer()
                if let batch = config.batch { navigation(total: batch.data.rowCount) }
                Button {
                    zoomed.toggle()
                } label: {
                    Image(systemName: zoomed ? "minus.magnifyingglass" : "plus.magnifyingglass")
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(zoomed ? "Ver toda la etiqueta" : "Ampliar la etiqueta")
                .help(zoomed ? "Ver toda la etiqueta" : "Ampliar la etiqueta")
            }
            .frame(minHeight: 24)
            ZStack {
                Color(nsColor: .underPageBackgroundColor)
                switch result {
                case .success(let proof): paper(proof)
                case .failure(let error):
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                        .symbolRenderingMode(.multicolor).padding()
                case nil: ProgressView().controlSize(.small)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(contrast == .increased ? 0.6 : 0.12))
            }
            status(result)
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 32, alignment: .topLeading)
            Divider()
            scaleControls
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
        .task(id: input) {
            let next = await VariableProofRenderer.shared.render(input)
            if !Task.isCancelled { response = next }
        }
    }

    @ViewBuilder private func navigation(total: Int) -> some View {
        Button {
            row = max(0, config.row - 1)
        } label: {
            Image(systemName: "chevron.left").frame(width: 14)
        }
        .disabled(config.row == 0)
        .accessibilityLabel("Fila anterior").help("Fila anterior")
        .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
        HStack(spacing: 4) {
            Text("Fila")
            TextField("Fila", value: Binding(
                get: { config.row + 1 },
                set: { row = min(total, max(1, $0)) - 1 }
            ), format: .number.grouping(.never))
            .multilineTextAlignment(.center).textFieldStyle(.roundedBorder)
            .frame(width: 48).accessibilityLabel("Ir a la fila")
            Text("de \(total)").foregroundStyle(.secondary)
        }
        .monospacedDigit()
        Button {
            row = min(total - 1, config.row + 1)
        } label: {
            Image(systemName: "chevron.right").frame(width: 14)
        }
        .disabled(config.row == total - 1)
        .accessibilityLabel("Fila siguiente").help("Fila siguiente")
        .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
    }

    private func paper(_ proof: VariableProof) -> some View {
        GeometryReader { geometry in
            let width = CGFloat(proof.image.width), height = CGFloat(proof.image.height)
            let viewport = geometry.size
            let fit = min(max(1, viewport.width - 56) / width, max(1, viewport.height - 48) / height)
            let scale = zoomed ? max(1, 2 * fit) : fit
            ScrollView(zoomed ? [.horizontal, .vertical] : []) {
                Image(decorative: proof.image, scale: 1)
                    .interpolation(.none).resizable()
                    .frame(width: width * scale, height: height * scale)
                    .overlay {
                        if let highlighted {
                            highlight(highlighted, proof: proof, scale: scale)
                        }
                    }
                    .clipped()
                    .background { Color.white.shadow(color: .black.opacity(0.18), radius: 4, y: 2) }
                    .padding(8)
                    .overlay { if !zoomed { RegistrationMarks().stroke(.secondary, lineWidth: 1) } }
                    .padding(8)
                    .frame(minWidth: viewport.width, minHeight: viewport.height)
            }
            .defaultScrollAnchor(.center)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(config.batch == nil ? "Diseño original" : "Etiqueta de la fila \(config.row + 1)")
        .accessibilityValue(proof.text)
    }

    @ViewBuilder private func highlight(_ id: UUID, proof: VariableProof, scale: CGFloat) -> some View {
        let canvas = CGRect(x: 0, y: 0, width: proof.image.width, height: proof.image.height)
        if let bounds = proof.bounds[id], bounds.intersects(canvas) {
            let rect = bounds.intersection(canvas).applying(CGAffineTransform(scaleX: scale, y: scale))
                .insetBy(dx: -3, dy: -3)
            RoundedRectangle(cornerRadius: 3)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
        } else if let anchor = document.elements.first(where: { $0.id == id })?.anchor(on: roll) {
            // An empty text has no glyph bounds. Show its insertion point instead.
            Circle().strokeBorder(Color.accentColor, lineWidth: 2).frame(width: 10, height: 10)
                .position(x: anchor.x * scale, y: anchor.y * scale)
        }
    }

    @ViewBuilder private func status(_ result: Result<VariableProof, Error>?) -> some View {
        if config.batch == nil {
            Label("El diseño original se conserva.", systemImage: "doc.on.doc")
                .foregroundStyle(.secondary)
        } else if case .success(let proof) = result {
            if proof.warnings.isEmpty {
                Label("Esta fila no tiene avisos.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            } else {
                Label(proof.warnings.map(\.message).joined(separator: " "), systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
            }
        } else {
            Color.clear.frame(height: 1)
        }
    }

    private var scaleControls: some View {
        HStack(spacing: 7) {
            Text("Densidad")
            TextField("8", text: $density)
                .textFieldStyle(.roundedBorder).frame(width: 64)
                .accessibilityLabel("Densidad en puntos por milímetro")
            Text("puntos/mm").foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if let size = config.size {
                let format = FloatingPointFormatStyle<Double>.number.locale(Locale(identifier: "es_AR"))
                    .grouping(.never).precision(.fractionLength(0...3))
                Text("\(size.widthMM, format: format) × \(size.heightMM, format: format) mm")
                    .fontWeight(.medium)
            } else {
                Label("Usá de 1 a 64", systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
            }
        }
        .monospacedDigit()
        .help("El PDF conserva los píxeles del lienzo. A mayor densidad, menor tamaño en milímetros.")
    }
}

private struct RegistrationMarks: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for x in [rect.minX, rect.maxX] {
                for y in [rect.minY, rect.maxY] {
                    path.move(to: CGPoint(x: x + (x == rect.minX ? 8 : -8), y: y))
                    path.addLine(to: CGPoint(x: x, y: y))
                    path.addLine(to: CGPoint(x: x, y: y + (y == rect.minY ? 8 : -8)))
                }
            }
        }
    }
}

private struct VariableProofRequest: Equatable, Sendable {
    let document: LabelDocument
    let roll: RollProfile
    let batch: VariableBatch?
    let row: Int
}

private struct VariableProof: Sendable {
    let image: CGImage
    let bounds: [UUID: CGRect]
    let warnings: [VariableWarning]
    let text: String
}

private struct VariableProofResponse: Sendable {
    let request: VariableProofRequest
    let result: Result<VariableProof, Error>
}

private actor VariableProofRenderer {
    static let shared = VariableProofRenderer()

    func render(_ request: VariableProofRequest) -> VariableProofResponse {
        let result = Result {
            try Task.checkCancellation()
            let preview = try request.batch?.preview(at: request.row)
            let label = try preview?.label ?? LabelRenderer.render(request.document, roll: request.roll)
            let document = preview?.document ?? request.document
            let values = document.elements.compactMap { element -> String? in
                guard !element.isHidden, case .text(let text) = element.content else { return nil }
                return text.value
            }
            return VariableProof(image: try label.bitmap.image(), bounds: label.bounds,
                                 warnings: preview?.warnings ?? [], text: values.joined(separator: ", "))
        }
        return VariableProofResponse(request: request, result: result)
    }
}
