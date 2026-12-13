import LabelCore
import SwiftUI

extension RollProfile {
    var editorDimensions: String { "\(size.width) × \(size.height) px" }

    var editorName: String? {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || value == editorDimensions ? nil : value
    }
}

struct CanvasHeader: View {
    let roll: RollProfile
    let showSettings: () -> Void
    @Binding var snap: Bool
    @Binding var grid: Bool

    var body: some View {
        HStack(spacing: 5) {
            Button(action: showSettings) {
                HStack(spacing: 6) {
                    Image(systemName: "tag")
                    if let name = roll.editorName {
                        Text(name).lineLimit(1).truncationMode(.tail)
                        Text("·")
                    }
                    Text(roll.editorDimensions).monospacedDigit().fixedSize()
                }
                .font(.callout.weight(.medium))
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Papel y calibración")
            .accessibilityHint("Abrí la configuración del papel.")
            Spacer(minLength: 8)
            Button { snap.toggle() } label: {
                MagnetSymbol().stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .butt))
                    .frame(width: 13, height: 14).rotationEffect(.degrees(36))
            }
            .buttonStyle(CanvasOptionStyle(active: snap))
            .keyboardShortcut("g", modifiers: [.command, .option])
            .help("Guías magnéticas (⌥⌘G). Mantené ⌥ al arrastrar para ignorarlas.")
            .accessibilityLabel("Guías magnéticas")
            .accessibilityValue(snap ? "Activadas" : "Desactivadas")
            .accessibilityAddTraits(snap ? .isSelected : [])

            Button { grid.toggle() } label: {
                Image(systemName: "square.grid.3x3")
            }
            .buttonStyle(CanvasOptionStyle(active: grid))
            .keyboardShortcut("'", modifiers: .command)
            .help("Cuadrícula de píxeles (⌘')")
            .accessibilityLabel("Cuadrícula de píxeles")
            .accessibilityValue(grid ? "Visible" : "Oculta")
            .accessibilityAddTraits(grid ? .isSelected : [])
        }
        .padding(.horizontal, 16).frame(height: 46)
    }
}

private struct MagnetSymbol: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = rect.width * 0.365
        let x = rect.midX, y = rect.maxY - radius - 1
        path.move(to: CGPoint(x: x - radius, y: rect.minY + 4))
        path.addLine(to: CGPoint(x: x - radius, y: y))
        path.addArc(center: CGPoint(x: x, y: y), radius: radius, startAngle: .degrees(180),
                    endAngle: .degrees(0), clockwise: true)
        path.addLine(to: CGPoint(x: x + radius, y: rect.minY + 4))
        for tip in [x - radius, x + radius] {
            path.move(to: CGPoint(x: tip, y: rect.minY))
            path.addLine(to: CGPoint(x: tip, y: rect.minY + 2.5))
        }
        return path
    }
}

private struct CanvasOptionStyle: ButtonStyle {
    let active: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 29, height: 27)
            .foregroundStyle(active ? Color.accentColor : .secondary)
            .background(active ? Color.accentColor.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

struct CanvasZoom: View {
    let viewport: EditorViewport
    @Binding var zoom: CGFloat?
    @ViewState private var showShortcuts = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: 0) {
            Button { zoom = viewport.zoomOut } label: {
                Image(systemName: "minus").frame(width: 33, height: 28).contentShape(Rectangle())
            }
            .disabled(viewport.scale <= viewport.zoomRange.lowerBound)
            .keyboardShortcut("-", modifiers: .command)
            .help("Alejar (⌘−)").accessibilityLabel("Alejar")
            Menu {
                Button("Ajustar al espacio") { zoom = nil }
                Divider()
                ForEach([5, 10, 25, 50, 75, 100, 150, 200, 300, 400, 600, 800, 1600, 3200], id: \.self) { percent in
                    let factor = CGFloat(percent) / 100
                    if viewport.zoomRange.contains(factor) {
                        Button("\(percent) %") { zoom = factor }
                    }
                }
                Divider()
                Button("Atajos del lienzo…") { showShortcuts = true }
            } label: {
                HStack(spacing: 4) {
                    Text("\(Int((viewport.scale * 100).rounded())) %")
                        .font(.callout.monospacedDigit().weight(.medium))
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                .frame(minWidth: 64)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Elegir zoom o consultar atajos")
            .accessibilityLabel("Zoom del lienzo")
            .accessibilityValue("\(Int((viewport.scale * 100).rounded())) por ciento")
            .popover(isPresented: $showShortcuts, arrowEdge: .top) { shortcuts }
            Button { zoom = viewport.zoomIn } label: {
                Image(systemName: "plus").frame(width: 33, height: 28).contentShape(Rectangle())
            }
            .disabled(viewport.scale >= viewport.zoomRange.upperBound)
            .keyboardShortcut("+", modifiers: .command)
            .help("Acercar (⌘+)").accessibilityLabel("Acercar")
            Divider().frame(height: 14)
            Button { zoom = nil } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .foregroundStyle(zoom == nil ? Color.accentColor : .primary)
                    .frame(width: 35, height: 28).contentShape(Rectangle())
            }
            .keyboardShortcut("0", modifiers: .command)
            .help("Ajustar al espacio (⌘0)").accessibilityLabel("Ajustar al espacio")
            .accessibilityAddTraits(zoom == nil ? .isSelected : [])
        }
        .buttonStyle(.plain)
        .padding(3)
        .background {
            if reduceTransparency { Capsule().fill(.background) }
            else { Capsule().fill(.regularMaterial) }
        }
        .overlay(Capsule().stroke(.primary.opacity(0.1), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.07), radius: 4, y: 2)
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Atajos del lienzo").font(.headline)
            DetailRow("Mover 1 px", "Flechas")
            DetailRow("Mover 10 px", "⇧ + flechas")
            DetailRow("Restringir a un eje", "⇧ + arrastrar")
            DetailRow("Ignorar el encaje", "⌥ + arrastrar")
            DetailRow("Guías magnéticas", "⌥⌘G")
            DetailRow("Cuadrícula", "⌘'")
            DetailRow("Duplicar capa", "⇧⌘D")
            DetailRow("Subir o bajar una capa", "⌘] / ⌘[")
            DetailRow("Al frente o al fondo", "⇧⌘] / ⇧⌘[")
            DetailRow("Cancelar o deseleccionar", "Esc")
            Divider()
            DetailRow("Acercar o alejar", "⌘+ / ⌘−")
            DetailRow("Ajustar al espacio", "⌘0")
        }
        .padding(16).frame(width: 285)
    }
}
