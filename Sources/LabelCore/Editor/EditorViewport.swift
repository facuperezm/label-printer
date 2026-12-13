import Foundation

/// Las medidas de interacción están en puntos de pantalla. El documento y
/// los contornos del renderizador se mantienen en píxeles de impresión.
public struct EditorViewport: Sendable {
    public static let zoomSteps: [CGFloat] = [0.01, 0.025, 0.05, 0.1, 0.125, 0.2, 0.25, 0.33, 0.5, 0.67,
                                              0.75, 1, 1.25, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 12, 16, 24, 32]
    public let fit: CGFloat
    public let scale: CGFloat
    public let contentSize: CGSize
    public let paper: CGRect
    public let zoomRange: ClosedRange<CGFloat>

    public init(canvas: CanvasSize, available: CGSize, zoom: CGFloat? = nil, magnification: CGFloat = 1) {
        let inset: CGFloat = 26
        let width = CGFloat(canvas.width), height = CGFloat(canvas.height)
        let maximum = min(32, 8192 / max(width, height))
        let horizontal = (available.width - 2 * inset) / width
        let vertical = (available.height - 2 * inset) / height
        fit = max(0.01, min(maximum, horizontal, vertical))
        zoomRange = min(0.1, fit)...maximum
        scale = max(zoomRange.lowerBound, min(maximum, (zoom ?? fit) * magnification))
        let w = width * scale, h = height * scale
        contentSize = CGSize(width: max(available.width, w + 2 * inset),
                             height: max(available.height, h + 2 * inset))
        paper = CGRect(x: (contentSize.width - w) / 2, y: (contentSize.height - h) / 2, width: w, height: h)
    }

    public var zoomIn: CGFloat {
        min(zoomRange.upperBound, Self.zoomSteps.first { $0 > scale + 0.001 } ?? zoomRange.upperBound)
    }

    public var zoomOut: CGFloat {
        max(zoomRange.lowerBound, Self.zoomSteps.last { $0 < scale - 0.001 } ?? zoomRange.lowerBound)
    }

    public func screenRect(_ box: CGRect) -> CGRect {
        CGRect(x: paper.minX + box.minX * scale, y: paper.minY + box.minY * scale,
               width: box.width * scale, height: box.height * scale)
    }

    public func selection(_ box: CGRect, for element: LabelElement) -> EditorSelection {
        EditorSelection(box: screenRect(box), element: element)
    }

    public func hit(at point: CGPoint, in elements: [LabelElement], bounds: [UUID: CGRect]) -> LabelElement? {
        guard paper.contains(point) else { return nil }
        // Un acierto directo tiene prioridad sobre la zona ampliada de una
        // capa vecina, incluso si esa capa está más arriba en la pila.
        for padding: CGFloat in [0, 5] {
            if let hit = elements.reversed().first(where: { element in
                guard element.isEditable, let box = bounds[element.id] else { return false }
                return screenRect(box).insetBy(dx: -padding, dy: -padding).contains(point)
            }) { return hit }
        }
        return nil
    }
}

public struct EditorSelection: Sendable {
    public let rect: CGRect
    public let handles: [EditorHandle]

    init(box: CGRect, element: LabelElement) {
        let width = max(20, box.width + 7), height = max(20, box.height + 7)
        rect = CGRect(x: box.midX - width / 2, y: box.midY - height / 2, width: width, height: height)
        if case .line = element.content {
            // Las líneas finas necesitan un lugar libre en el centro para moverlas.
            handles = width >= 38 && height >= 38 ? EditorHandle.allCases : [.top, .right, .bottom, .left]
        } else {
            handles = [.topLeft, .topRight, .bottomLeft, .bottomRight]
        }
    }

    public func handle(at point: CGPoint) -> EditorHandle? {
        handles.first { handle in
            let center = handle.point(in: rect)
            return abs(center.x - point.x) <= 7 && abs(center.y - point.y) <= 7
        }
    }
}
