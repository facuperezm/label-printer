import SwiftUI

struct SystemPrintPreview: View {
    let image: CGImage
    let settings: SystemPrintSettings
    let detail: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    private var width: String { SystemPrintDraft.format(settings.widthMM) + " mm" }
    private var height: String { SystemPrintDraft.format(settings.heightMM) + " mm" }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let fit = min(max(1, size.width - 72) / settings.widthMM,
                          max(1, size.height - 72) / settings.heightMM)
            ZStack {
                if detail {
                    let pixels = Double(max(image.width, image.height))
                    let scale = max(2 * fit, pixels / max(settings.widthMM, settings.heightMM))
                    ScrollView([.horizontal, .vertical]) {
                        label(scale: scale).padding(12)
                            .frame(minWidth: size.width, minHeight: size.height)
                    }
                    .defaultScrollAnchor(.center)
                } else {
                    let rect = CGRect(x: (size.width - settings.widthMM * fit) / 2 + 12,
                                      y: (size.height - settings.heightMM * fit) / 2 + 12,
                                      width: settings.widthMM * fit, height: settings.heightMM * fit)
                    label(scale: fit).position(x: rect.midX, y: rect.midY)
                    guides(around: rect)
                }
            }
            .frame(width: size.width, height: size.height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Etiqueta de \(width) de ancho por \(height) de alto")
        }
        .background(Color(nsColor: .underPageBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(.primary.opacity(contrast == .increased ? 0.6 : 0.12))
        }
    }

    private func label(scale: Double) -> some View {
        Image(decorative: image, scale: 1)
            .interpolation(.none).resizable()
            .frame(width: settings.widthMM * scale, height: settings.heightMM * scale)
            .background { Color.white.shadow(color: .black.opacity(0.16), radius: 3, y: 2) }
    }

    @ViewBuilder private func guides(around rect: CGRect) -> some View {
        let x = rect.minX - 10, y = rect.minY - 10
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
            for edge in [rect.minX, rect.maxX] {
                path.move(to: CGPoint(x: edge, y: y - 3))
                path.addLine(to: CGPoint(x: edge, y: y + 3))
            }
            for edge in [rect.minY, rect.maxY] {
                path.move(to: CGPoint(x: x - 3, y: edge))
                path.addLine(to: CGPoint(x: x + 3, y: edge))
            }
        }
        .stroke(.secondary, lineWidth: 1)
        Group {
            Text(width).position(x: rect.midX, y: y - 15)
            Text(height).rotationEffect(.degrees(-90)).position(x: x - 15, y: rect.midY)
        }
        .font(.callout.monospacedDigit().weight(.medium))
    }
}
