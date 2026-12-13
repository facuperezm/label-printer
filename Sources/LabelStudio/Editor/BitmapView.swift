import LabelCore
import SwiftUI

struct BitmapView: View, Equatable {
    let bitmap: MonochromeBitmap
    var label = "Vista previa monocromática"

    var body: some View {
        if let image = try? bitmap.image() {
            // Image.resizable puede volver a suavizar los bordes al ampliar.
            // Dibujar la imagen directamente preserva los puntos de impresión.
            Canvas(opaque: true) { context, size in
                context.draw(Image(decorative: image, scale: 1).interpolation(.none),
                             in: CGRect(origin: .zero, size: size))
            }
            .aspectRatio(CGFloat(bitmap.size.width) / CGFloat(bitmap.size.height), contentMode: .fit)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
        } else {
            Image(systemName: "exclamationmark.triangle")
                .accessibilityLabel("No se pudo generar la vista previa")
        }
    }
}

struct DocumentThumbnail: View, Equatable {
    let document: LabelDocument
    let roll: RollProfile
    @ViewState private var preview: CGImage?
    @ViewState private var failed = false

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.document.elements == rhs.document.elements && lhs.roll == rhs.roll
    }

    var body: some View {
        let ratio = CGFloat(roll.size.width) / CGFloat(roll.size.height)
        Color.white
            .aspectRatio(ratio, contentMode: .fit)
            .overlay {
                if let preview {
                    Image(decorative: preview, scale: 1)
                        .resizable()
                        .interpolation(.high)
                } else if failed {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.black)
                        .accessibilityLabel("No se pudo generar la miniatura")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
            .task(id: self, priority: .utility) {
                let image = await ThumbnailRenderer.shared.image(for: document, roll: roll)
                guard !Task.isCancelled else { return }
                preview = image
                failed = image == nil
            }
    }
}

// Serializar este trabajo evita reservar muchos mapas de 2048 × 2048 a la
// vez al abrir la barra lateral. Cada fila sólo conserva su versión reducida.
private actor ThumbnailRenderer {
    static let shared = ThumbnailRenderer()

    func image(for document: LabelDocument, roll: RollProfile) -> CGImage? {
        guard !Task.isCancelled,
              let original = try? LabelRenderer.render(document, roll: roll).bitmap.image(),
              !Task.isCancelled else { return nil }
        let scale = 256 / CGFloat(max(original.width, original.height))
        guard scale < 1 else { return original }
        let width = max(1, Int((CGFloat(original.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(original.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(original, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}

extension LabelElement {
    var symbol: String {
        switch content {
        case .text: "textformat"
        case .line: width >= height ? "minus" : "rectangle.portrait.fill"
        case .image: "photo"
        }
    }
}

extension LabelDocument {
    var displayName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Sin título" : name
    }
}
