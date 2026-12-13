import LabelCore
import SwiftUI

struct CanvasOverlay: View {
    let viewport: EditorViewport
    let selection: EditorSelection?
    let placement: EditorPlacement?
    let activeHandle: EditorHandle?
    let canEdit: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let selection {
                let rect = selection.rect
                Rectangle()
                    .stroke(.white.opacity(0.9), lineWidth: 3)
                    .overlay(Rectangle().stroke(canEdit ? Color.accentColor : .gray,
                        style: StrokeStyle(lineWidth: contrast == .increased ? 2 : 1.25,
                                           dash: canEdit ? [] : [4, 3])))
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                if canEdit {
                    ForEach(selection.handles, id: \.self) { handle in
                        let highlighted = handle == activeHandle
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(highlighted ? Color.accentColor : .white)
                            .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color.accentColor, lineWidth: 1.35))
                            .frame(width: highlighted ? 9 : 7, height: highlighted ? 9 : 7)
                            .position(handle.point(in: rect))
                            .zIndex(1)
                    }
                }
            }
            if let placement {
                let paper = viewport.paper
                let guides = Path { path in
                    if let guide = placement.guideX {
                        let x = paper.minX + guide * viewport.scale
                        path.move(to: CGPoint(x: x, y: paper.minY - 9))
                        path.addLine(to: CGPoint(x: x, y: paper.maxY + 9))
                    }
                    if let guide = placement.guideY {
                        let y = paper.minY + guide * viewport.scale
                        path.move(to: CGPoint(x: paper.minX - 9, y: y))
                        path.addLine(to: CGPoint(x: paper.maxX + 9, y: y))
                    }
                }
                guides.stroke(.white.opacity(0.72), lineWidth: 2.5)
                guides.stroke(Color(nsColor: .systemPink),
                              style: StrokeStyle(lineWidth: contrast == .increased ? 2 : 1, dash: [5, 2]))
            }
        }
        .frame(width: viewport.contentSize.width, height: viewport.contentSize.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct PixelGrid: View {
    let scale: CGFloat
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // A gran aumento se ve cada píxel. Al alejarse, las líneas siguen
        // coincidiendo con múltiplos enteros de la cuadrícula de impresión.
        let step = [1, 2, 5, 10, 20, 50, 100, 200, 500, 1000].first { CGFloat($0) * scale >= 8 } ?? 1000
        Canvas { context, size in
            let spacing = CGFloat(step) * scale
            var path = Path()
            for x in stride(from: spacing, to: size.width, by: spacing) {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: spacing, to: size.height, by: spacing) {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.black.opacity(contrast == .increased ? 0.36 : 0.18)),
                           lineWidth: 1 / displayScale)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
