import Foundation

public enum EditorHandle: CaseIterable, Sendable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    /// La dirección también identifica el borde opuesto que queda fijo.
    public var direction: CGVector {
        switch self {
        case .topLeft: CGVector(dx: -1, dy: -1)
        case .top: CGVector(dx: 0, dy: -1)
        case .topRight: CGVector(dx: 1, dy: -1)
        case .right: CGVector(dx: 1, dy: 0)
        case .bottomRight: CGVector(dx: 1, dy: 1)
        case .bottom: CGVector(dx: 0, dy: 1)
        case .bottomLeft: CGVector(dx: -1, dy: 1)
        case .left: CGVector(dx: -1, dy: 0)
        }
    }

    public func point(in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.midX + direction.dx * rect.width / 2,
                y: rect.midY + direction.dy * rect.height / 2)
    }
}

public struct EditorPlacement: Equatable, Sendable {
    public let element: LabelElement
    public let bounds: CGRect
    public let guideX: CGFloat?
    public let guideY: CGFloat?

    init(_ element: LabelElement, bounds: CGRect, guideX: CGFloat? = nil, guideY: CGFloat? = nil) {
        self.element = element
        self.bounds = bounds
        self.guideX = guideX
        self.guideY = guideY
    }
}

/// Se crea al presionar el mouse. Cada muestra usa la traslación total desde
/// ese punto, evitando acumular errores de redondeo o encaje entre cuadros.
public struct EditorTransform: Sendable {
    private let layout: EditorLayout
    private let original: LabelElement
    private let frame: CGRect
    private let horizontal: AxisGuides
    private let vertical: AxisGuides

    public init(element: LabelElement, roll: RollProfile, bounds: [UUID: CGRect]) {
        let layout = EditorLayout(roll: roll)
        self.layout = layout
        original = element
        frame = bounds[element.id] ?? CGRect(origin: element.anchor(on: roll), size: .zero)
        let others = bounds.compactMap { id, box in id == element.id || box.isEmpty ? nil : box }
        let center = layout.center
        horizontal = AxisGuides(limit: roll.size.width, center: center.x, others: others,
                                lower: \.minX, middle: \.midX, upper: \.maxX)
        vertical = AxisGuides(limit: roll.size.height, center: center.y, others: others,
                              lower: \.minY, middle: \.midY, upper: \.maxY)
    }

    public func move(by delta: CGSize, tolerance: CGFloat = 0) -> EditorPlacement {
        guard delta != .zero, delta.width.isFinite, delta.height.isFinite else {
            return EditorPlacement(original, bounds: frame)
        }
        let x = horizontal.match(lower: frame.minX, upper: frame.maxX, delta: delta.width, tolerance: tolerance)
        let y = vertical.match(lower: frame.minY, upper: frame.maxY, delta: delta.height, tolerance: tolerance)
        var moved = layout.translated(original,
            dx: delta.width == 0 ? 0 : delta.width + (x?.correction ?? 0),
            dy: delta.height == 0 ? 0 : delta.height + (y?.correction ?? 0))
        // El encaje y los controles del inspector deben elegir el mismo píxel
        // incluso cuando el contorno de la tinta tiene una medida fraccionaria.
        if delta.width != 0, let x {
            if x.target == 0, x.source == frame.minX + delta.width {
                moved = layout.aligned(moved, to: .left)
            } else if x.target == CGFloat(layout.roll.size.width), x.source == frame.maxX + delta.width {
                moved = layout.aligned(moved, to: .right)
            } else if x.target == layout.center.x, x.source == frame.midX + delta.width {
                moved = layout.aligned(moved, to: .horizontalCenter)
            }
        }
        if delta.height != 0, let y {
            if y.target == 0, y.source == frame.minY + delta.height {
                moved = layout.aligned(moved, to: .top)
            } else if y.target == CGFloat(layout.roll.size.height), y.source == frame.maxY + delta.height {
                moved = layout.aligned(moved, to: .bottom)
            } else if y.target == layout.center.y, y.source == frame.midY + delta.height {
                moved = layout.aligned(moved, to: .verticalCenter)
            }
        }
        let box = layout.measure(moved) ?? frame
        return EditorPlacement(moved, bounds: box,
            guideX: x.flatMap { $0.guide(at: $0.source + box.minX - frame.minX - delta.width) },
            guideY: y.flatMap { $0.guide(at: $0.source + box.minY - frame.minY - delta.height) })
    }

    public func resize(_ handle: EditorHandle, by delta: CGSize, tolerance: CGFloat = 0) -> EditorPlacement {
        guard !frame.isEmpty, delta != .zero, delta.width.isFinite, delta.height.isFinite else {
            return EditorPlacement(original, bounds: frame)
        }
        let d = handle.direction
        let dragged = handle.point(in: frame)
        var dx = d.dx == 0 ? 0 : delta.width
        var dy = d.dy == 0 ? 0 : delta.height
        let proportional: Bool
        switch original.content {
        case .line: proportional = false
        case .text, .image: proportional = true
        }

        // Proyectar el movimiento sobre la diagonal evita deformar imágenes,
        // códigos y letras si el puntero se aparta de la esquina.
        let vx = d.dx * frame.width, vy = d.dy * frame.height
        var growth = (vx * dx + vy * dy) / (vx * vx + vy * vy)
        if proportional {
            dx = vx * growth
            dy = vy * growth
        }
        let x = dx == 0 ? nil : horizontal.match(edge: dragged.x + dx, tolerance: tolerance)
        let y = dy == 0 ? nil : vertical.match(edge: dragged.y + dy, tolerance: tolerance)
        if proportional {
            let corrections = [x.map { $0.correction / vx }, y.map { $0.correction / vy }].compactMap { $0 }
            growth += corrections.min(by: { abs($0) < abs($1) }) ?? 0
        } else {
            dx += x?.correction ?? 0
            dy += y?.correction ?? 0
        }

        let availableWidth = max(frame.width, d.dx < 0 ? frame.maxX : CGFloat(layout.roll.size.width) - frame.minX)
        let availableHeight = max(frame.height, d.dy < 0 ? frame.maxY : CGFloat(layout.roll.size.height) - frame.minY)
        var result = original
        switch original.content {
        case .line:
            let width = min(availableWidth, frame.width + dx * d.dx)
            let height = min(availableHeight, frame.height + dy * d.dy)
            result = layout.sized(original, width: d.dx == 0 ? nil : Int(width.rounded()),
                                  height: d.dy == 0 ? nil : Int(height.rounded()))
        case .image:
            let ratio = frame.width / frame.height
            let scale = min(1 + growth, availableWidth / frame.width, availableHeight / frame.height)
            if frame.width >= frame.height {
                result = layout.sized(original, width: Int((frame.width * scale).rounded()), aspectRatio: ratio)
            } else {
                result = layout.sized(original, height: Int((frame.height * scale).rounded()), aspectRatio: ratio)
            }
        case .text(var style):
            let size = Int((CGFloat(style.size) * (1 + growth)).rounded())
            style.size = min(layout.textSizeRange.upperBound, max(layout.textSizeRange.lowerBound, size))
            result.content = .text(style)
        }
        guard result != original else {
            return EditorPlacement(original, bounds: frame)
        }
        if case .text = result.content {
            guard let box = layout.measure(result) else { return EditorPlacement(original, bounds: frame) }
            let offsetX = d.dx == 0 ? 0 : (d.dx < 0 ? frame.maxX - box.maxX : frame.minX - box.minX)
            let offsetY = d.dy == 0 ? 0 : (d.dy < 0 ? frame.maxY - box.maxY : frame.minY - box.minY)
            result = layout.translated(result, dx: offsetX, dy: offsetY)
        } else {
            let x = fixedAnchor(length: &result.width, direction: d.dx, min: frame.minX, max: frame.maxX,
                                offset: layout.roll.offsetX, proportional: proportional)
            let y = fixedAnchor(length: &result.height, direction: d.dy, min: frame.minY, max: frame.maxY,
                                offset: layout.roll.offsetY, proportional: proportional)
            result = layout.positioned(result, x: x, y: y)
        }
        let resized = layout.measure(result) ?? frame
        let edge = handle.point(in: resized)
        return EditorPlacement(result, bounds: resized, guideX: x?.guide(at: edge.x), guideY: y?.guide(at: edge.y))
    }

    private func fixedAnchor(length: inout Int, direction: CGFloat, min lower: CGFloat, max upper: CGFloat,
                             offset: Int, proportional: Bool) -> Int? {
        guard direction != 0 else { return nil }
        // Invertir el redondeo del renderizador desde el extremo fijo. En el
        // origen una línea impar sólo puede empezar en -1 o +1. Elegimos el
        // largo par interior cuando es posible, sin alterar proporciones.
        var origin = direction < 0 ? Int(upper) - length : Int(lower)
        if origin == 0, !proportional, length > 1, !length.isMultiple(of: 2) {
            length -= 1
            if direction < 0 { origin += 1 }
        }
        let half = origin <= 0 ? (length + 1) / 2 : length / 2
        return origin + half - offset
    }
}

private struct AxisGuides: Sendable {
    private let centers: [CGFloat]
    private let edges: [CGFloat]

    init(limit: Int, center: CGFloat, others: [CGRect],
         lower: KeyPath<CGRect, CGFloat>, middle: KeyPath<CGRect, CGFloat>, upper: KeyPath<CGRect, CGFloat>) {
        centers = [center] + others.map { $0[keyPath: middle] }.sorted()
        edges = [0, CGFloat(limit)] + others.flatMap { [$0[keyPath: lower], $0[keyPath: upper]] }.sorted()
    }

    struct Match {
        let source: CGFloat
        let target: CGFloat
        var correction: CGFloat { target - source }

        func guide(at coordinate: CGFloat) -> CGFloat? {
            abs(coordinate - target) <= 0.5 ? target : nil
        }
    }

    func match(lower: CGFloat, upper: CGFloat, delta: CGFloat, tolerance: CGFloat) -> Match? {
        guard tolerance > 0 else { return nil }
        // Durante un movimiento restringido se puede marcar la coincidencia
        // en el otro eje, sin desplazarlo.
        let tolerance = delta == 0 ? min(tolerance, 0.5) : tolerance
        var best: Match?
        consider((lower + upper) / 2 + delta, targets: centers, tolerance: tolerance, best: &best)
        consider(lower + delta, targets: edges, tolerance: tolerance, best: &best)
        consider(upper + delta, targets: edges, tolerance: tolerance, best: &best)
        return best
    }

    func match(edge: CGFloat, tolerance: CGFloat) -> Match? {
        guard tolerance > 0 else { return nil }
        var best: Match?
        consider(edge, targets: edges, tolerance: tolerance, best: &best)
        consider(edge, targets: centers, tolerance: tolerance, best: &best)
        return best
    }

    private func consider(_ source: CGFloat, targets: [CGFloat], tolerance: CGFloat, best: inout Match?) {
        for target in targets {
            let distance = abs(target - source)
            guard distance <= tolerance, distance < abs(best?.correction ?? .infinity) else { continue }
            best = Match(source: source, target: target)
        }
    }
}
