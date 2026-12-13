import LabelCore
import SwiftUI

struct CodeSymbolSheet: View {
    private let roll: RollProfile
    private let onInsert: (LabelElement) -> Void
    private var size: CanvasSize { roll.size }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @FocusState private var editing: Bool
    @ViewState private var kind = CodeSymbol.Kind.qr
    @ViewState private var text = ""
    @ViewState private var preview: SymbolPreview?
    @ViewState private var actualSize = false

    init(size: CanvasSize, onInsert: @escaping (LabelElement) -> Void) {
        var roll = RollProfile()
        roll.size = size
        self.init(roll: roll, onInsert: onInsert)
    }

    init(roll: RollProfile, onInsert: @escaping (LabelElement) -> Void) {
        self.roll = roll
        self.onInsert = onInsert
    }

    var body: some View {
        let request = SymbolRequest(kind: kind, text: text, roll: roll)
        let current = preview?.request == request ? preview : nil
        let symbol = try? current?.result.get()
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Insertar código").font(.title2.bold())
                    Spacer()
                    Picker("Tipo de código", selection: $kind) {
                        Label("QR", systemImage: "qrcode").tag(CodeSymbol.Kind.qr)
                        Label("Code 128", systemImage: "barcode").tag(CodeSymbol.Kind.code128)
                    }
                    .labelStyle(.titleAndIcon).labelsHidden().pickerStyle(.segmented).fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(kind == .qr ? "Enlace o texto" : "Número o identificador").font(.headline)
                    TextField(kind == .qr ? "Escribí o pegá el contenido" : "Por ejemplo, 001234",
                              text: $text, axis: .vertical)
                        .lineLimit(2, reservesSpace: true)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .focused($editing)
                        .accessibilityLabel("Contenido del código")
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text("Vista previa").font(.headline)
                        Spacer()
                        Text("\(size.width) × \(size.height) px")
                            .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        if fit < 1 {
                            Button {
                                actualSize.toggle()
                            } label: {
                                Image(systemName: actualSize ? "arrow.down.right.and.arrow.up.left" : "plus.magnifyingglass")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(actualSize ? "Ver toda la etiqueta" : "Ver al 100 %")
                            .help(actualSize ? "Ver toda la etiqueta" : "Ver al 100 %")
                            .disabled(symbol == nil)
                        }
                    }
                    sample(current)
                        .frame(maxWidth: .infinity)
                        .frame(height: 220)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    Group {
                        if let warning = symbol?.warning {
                            Label(warning, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.primary, .orange)
                        } else {
                            Text("Se inserta como imagen. Conservá el tamaño y dejá libre el borde blanco.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 32, alignment: .topLeading)
                }
            }
            .padding(20)
            Divider()
            HStack {
                if let symbol {
                    Text("\(symbol.pixelsPerModule) px por módulo")
                        .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        .help("Ancho del cuadrado o de la barra más fina del código.")
                }
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Insertar") {
                    guard let symbol else { return }
                    onInsert(symbol.element)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(symbol == nil)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
        }
        .frame(width: 532)
        .onAppear { editing = true }
        .task(id: request) {
            guard !request.text.isEmpty else { preview = nil; return }
            let result = await SymbolRenderer.shared.render(request)
            guard !Task.isCancelled else { return }
            preview = result
        }
    }

    private var fit: CGFloat {
        let factor = min(456 / CGFloat(size.width), 192 / CGFloat(size.height))
        return factor < 1 ? factor : floor(factor * displayScale) / displayScale
    }

    @ViewBuilder
    private func sample(_ current: SymbolPreview?) -> some View {
        if case .success(let symbol) = current?.result {
            let zoom = actualSize && fit < 1
            let scale = zoom ? 1 : fit
            let paper = BitmapView(bitmap: symbol.bitmap, label: "Vista previa de \(kind.rawValue) sobre una etiqueta vacía")
                .frame(width: CGFloat(size.width) * scale, height: CGFloat(size.height) * scale)
                .padding(3)
                .background(.white, in: RoundedRectangle(cornerRadius: 4))
                .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
                .padding(10)
            if zoom {
                ScrollView([.horizontal, .vertical]) { paper }.defaultScrollAnchor(.center)
            } else {
                paper
            }
        } else if case .failure(let error) = current?.result {
            Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.primary, .orange)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 340)
        } else if text.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "text.cursor").font(.title)
                Text(kind == .qr ? "Pegá un enlace o escribí un texto para ver el QR."
                     : "Usá letras sin tildes, números y signos básicos.")
            }
            .foregroundStyle(.secondary)
        } else {
            ProgressView("Generando código…").controlSize(.small)
        }
    }
}

private struct SymbolRequest: Equatable, Sendable {
    let kind: CodeSymbol.Kind
    let text: String
    let roll: RollProfile

    static func == (lhs: Self, rhs: Self) -> Bool {
        // Dos textos visualmente iguales pueden codificar bytes distintos.
        lhs.kind == rhs.kind && lhs.text.utf8.elementsEqual(rhs.text.utf8)
            && lhs.roll.size == rhs.roll.size && lhs.roll.threshold == rhs.roll.threshold
            && lhs.roll.offsetX == rhs.roll.offsetX && lhs.roll.offsetY == rhs.roll.offsetY
    }
}

private struct SymbolPreview: Sendable {
    let request: SymbolRequest
    let result: Result<CodeSymbol, Error>
}

// Los lienzos grandes se procesan de a uno sin bloquear la escritura.
private actor SymbolRenderer {
    static let shared = SymbolRenderer()

    func render(_ request: SymbolRequest) -> SymbolPreview? {
        guard !Task.isCancelled else { return nil }
        return SymbolPreview(request: request, result: Result {
            try CodeSymbol(kind: request.kind, text: request.text, roll: request.roll)
        })
    }
}
