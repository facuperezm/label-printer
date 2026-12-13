import LabelCore
import SwiftUI

struct PaperSizeEditor: View {
    @Binding var size: CanvasSize

    private struct Preset: Identifiable {
        let title: String
        let size: CanvasSize
        var id: CanvasSize { size }
    }

    private var presets: [Preset] {
        var items = [Preset(title: "Pequeña · 228 × 96 px", size: .standard),
                     Preset(title: "Corta · 176 × 96 px", size: .short)]
        for (title, w, h) in [("40 × 20 mm", 320, 160), ("50 × 30 mm", 400, 240),
                               ("62 × 29 mm", 496, 232), ("100 × 150 mm", 800, 1200)] {
            if let size = CanvasSize(width: w, height: h) {
                items.append(Preset(title: "\(title) · \(w) × \(h) px", size: size))
            }
        }
        return items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tamaño del lienzo").font(.headline)
                Spacer()
                Menu {
                    ForEach(presets) { preset in
                        Button(preset.title) { size = preset.size }
                    }
                } label: {
                    Text(presets.first { $0.size == size }?.title ?? "Personalizado")
                }.fixedSize()
            }
            HStack(alignment: .bottom, spacing: 14) {
                PixelField("Ancho (px)", value: dimension(width: true), range: CanvasSize.allowed)
                Button {
                    if let rotated = CanvasSize(width: size.height, height: size.width) { size = rotated }
                } label: {
                    Image(systemName: "arrow.left.arrow.right").frame(height: 16)
                }.help("Intercambiar ancho y alto del lienzo").accessibilityLabel("Intercambiar ancho y alto")
                PixelField("Alto (px)", value: dimension(width: false), range: CanvasSize.allowed)
            }
            Text("Los formatos parten de 8 puntos por milímetro. Al imprimir con macOS podés ajustar el tamaño físico y elegir la impresora.")
                .fixedSize(horizontal: false, vertical: true).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func dimension(width: Bool) -> Binding<Int> {
        Binding(get: { width ? size.width : size.height }, set: { newValue in
            if let changed = CanvasSize(width: width ? newValue : size.width, height: width ? size.height : newValue) {
                size = changed
            }
        })
    }
}
