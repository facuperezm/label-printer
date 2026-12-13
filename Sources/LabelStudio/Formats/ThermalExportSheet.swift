import AppKit
import LabelCore
import SwiftUI
import UniformTypeIdentifiers

struct ThermalExportSheet: View {
    let bitmap: MonochromeBitmap
    let name: String

    private enum Language: String, CaseIterable {
        case zpl = "ZPL II"
        case tspl = "TSPL/TSPL2"
        case escPOS = "ESC/POS"
    }

    @Environment(\.dismiss) private var dismiss
    @ViewState private var language = Language.zpl
    @ViewState private var orientation = ThermalOrientation.original
    @ViewState private var resolution = TSPLResolution.dpi203
    @ViewState private var classic = false
    @ViewState private var preview: ThermalPreview?
    @ViewState private var saving = false
    @ViewState private var saveError: String?

    private var format: ThermalFormat {
        switch language {
        case .zpl: .zpl
        case .tspl: .tspl(resolution: resolution)
        case .escPOS: classic ? .escPOS : .escPOSGraphics
        }
    }

    private var filename: String {
        let invalid = CharacterSet(charactersIn: "/:\\").union(.controlCharacters)
        let clean = name.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let suffix = "." + format.fileExtension
        var base = String(clean.prefix(240))
        while base.utf8.count > 240 { base.removeLast() }
        if base.lowercased().hasSuffix(suffix) { base.removeLast(suffix.count) }
        return (base.isEmpty ? "Etiqueta" : base) + suffix
    }

    var body: some View {
        let input = ThermalPreview.Input(bitmap: bitmap, orientation: orientation)
        let current = preview?.input == input ? preview : nil
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Exportar archivo térmico").font(.title2.bold())
                Text("Guardá una etiqueta en tu Mac sin enviarla a una impresora.")
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 22) {
                proof(current)
                options
            }
            Divider()
            HStack(spacing: 10) {
                Label(filename, systemImage: "doc")
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                Button("Cancelar", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Guardar…") {
                    guard let current, !saving else { return }
                    saving = true
                    Task { await save(current.raster, as: format) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(current == nil)
            }
        }
        .padding(22)
        .frame(width: 600)
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .task(id: input) {
            let result = await Task.detached(priority: .userInitiated) { ThermalPreview(input) }.value
            if !Task.isCancelled { preview = result }
        }
        .alert("No se pudo guardar el archivo", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) {
            Button("Aceptar") { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
    }

    private func proof(_ current: ThermalPreview?) -> some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(.quaternary)
                if let current {
                    if let image = current.image {
                        Image(image, scale: 1, label: Text("Vista previa de \(name)"))
                            .interpolation(.none).resizable().scaledToFit()
                            .shadow(color: .black.opacity(0.16), radius: 3, y: 1)
                            .padding(16)
                    } else {
                        Label("Sin vista previa", systemImage: "photo")
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(height: 152)
            if let current {
                let raster = current.raster
                Text("\(raster.width) × \(raster.height) puntos")
                    .font(.headline).monospacedDigit()
                dimensions(current)
                    .font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .frame(width: 210).frame(minHeight: 204, alignment: .top)
    }

    @ViewBuilder private func dimensions(_ current: ThermalPreview) -> some View {
        let raster = current.raster
        let paddedWidth = raster.bytesPerRow * 8
        if current.blank {
            Label("Etiqueta en blanco", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        } else if case .tspl(let resolution) = format {
            let density = Double(resolution.dotsPerMillimeter)
            let digits = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...3)).rounded(rule: .up)
            Text("\(Double(raster.width) / density, format: digits) × \(Double(raster.height) / density, format: digits) mm")
        } else if format != .escPOSGraphics && paddedWidth > raster.width {
            Text("\(paddedWidth) puntos de ancho con relleno")
                .help("Cada fila se completa con blanco a la derecha hasta ocupar un número entero de bytes.")
        } else {
            Text("Un píxel por punto")
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Lenguaje", selection: $language) {
                ForEach(Language.allCases, id: \.self) { language in
                    Text(language.rawValue).tag(language)
                }
            }
            .pickerStyle(.segmented).labelsHidden()
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Orientación")
                    Picker("Orientación", selection: $orientation) {
                        Text("Original").tag(ThermalOrientation.original)
                        Text("90° a la derecha").tag(ThermalOrientation.clockwise)
                        Text("180°").tag(ThermalOrientation.upsideDown)
                        Text("90° a la izquierda").tag(ThermalOrientation.counterclockwise)
                    }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
                }
                GridRow {
                    switch language {
                    case .zpl:
                        Text("Resolución")
                        Text("Nativa del cabezal").foregroundStyle(.secondary).frame(minHeight: 24)
                    case .tspl:
                        Text("Resolución")
                        Picker("Resolución", selection: $resolution) {
                            ForEach(TSPLResolution.allCases, id: \.self) { dpi in
                                Text("\(dpi.rawValue) ppp · \(dpi.dotsPerMillimeter) puntos/mm").tag(dpi)
                            }
                        }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
                    case .escPOS:
                        Text("Comando")
                        Picker("Comando", selection: $classic) {
                            Text("GS ( L · Gráficos").tag(false)
                            Text("GS v 0 · Clásico").tag(true)
                        }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Text(compatibility)
                .font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var compatibility: String {
        switch format {
        case .zpl:
            "Requiere ZPL II con ^GF. Usá un rollo ya configurado y verificá que la imagen entre en el área imprimible."
        case .tspl:
            "Requiere BITMAP binario. Elegí la resolución del cabezal para definir el tamaño en milímetros. Se conserva la separación configurada."
        case .escPOSGraphics:
            "Requiere GS ( L con las funciones 112 y 50. Usá el modo estándar, al inicio de línea y con el búfer vacío."
        case .escPOS:
            "GS v 0 es un comando antiguo. Verificá que tu modelo lo admita en modo estándar, al inicio de línea y con el búfer vacío."
        }
    }

    private func save(_ raster: ThermalRaster, as format: ThermalFormat) async {
        defer { saving = false }
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try raster.data(for: format)
            }.value
            let panel = NSSavePanel()
            panel.title = "Guardar archivo térmico"
            panel.nameFieldStringValue = filename
            panel.isExtensionHidden = false
            if let type = UTType(filenameExtension: format.fileExtension, conformingTo: .data) {
                panel.allowedContentTypes = [type]
            }
            guard await panel.begin() == .OK, let url = panel.url else { return }
            try await Task.detached(priority: .userInitiated) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                try data.write(to: url, options: .atomic)
            }.value
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

private struct ThermalPreview: Sendable {
    struct Input: Equatable, Sendable {
        let bitmap: MonochromeBitmap
        let orientation: ThermalOrientation
    }

    let input: Input
    let raster: ThermalRaster
    let image: CGImage?
    let blank: Bool

    init(_ input: Input) {
        self.input = input
        raster = ThermalRaster(bitmap: input.bitmap, orientation: input.orientation)
        image = try? raster.image()
        blank = input.bitmap.isBlank
    }
}
