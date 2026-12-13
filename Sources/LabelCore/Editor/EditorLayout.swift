import CoreText
import Foundation
import ImageIO

public enum EditorAlignment: CaseIterable, Sendable {
    case left, horizontalCenter, right, top, verticalCenter, bottom
}

/// El inspector muestra el ancla antes de calibrar. El renderizador ya entrega
/// los contornos en píxeles de la vista previa, con el ajuste del rollo aplicado.
public struct EditorLayout: Sendable {
    public let roll: RollProfile

    public init(roll: RollProfile) {
        self.roll = roll
    }

    var center: CGPoint {
        CGPoint(x: CanvasSize.standard.width / 2 + roll.size.originX + roll.offsetX,
                y: CanvasSize.standard.height / 2 + roll.size.originY + roll.offsetY)
    }

    public var textSizeRange: ClosedRange<Int> {
        4...(roll.size.supportsL11 ? CanvasSize.standard.height : 512)
    }

    // Incluimos tanto el origen lógico como el borde físico. Así se puede
    // alinear una línea fina al primer píxel aunque haya un ajuste positivo.
    public var xRange: ClosedRange<Int> {
        min(0, -roll.offsetX)...max(roll.size.width, roll.size.width - roll.offsetX)
    }

    public var yRange: ClosedRange<Int> {
        min(0, -roll.offsetY)...max(roll.size.height, roll.size.height - roll.offsetY)
    }

    public func position(of element: LabelElement) -> CGPoint {
        CGPoint(x: element.x + roll.size.originX, y: element.y + roll.size.originY)
    }

    public func positioned(_ element: LabelElement, x: Int? = nil, y: Int? = nil) -> LabelElement {
        let current = position(of: element)
        var result = element
        if let x { result.x += min(xRange.upperBound, max(xRange.lowerBound, x)) - Int(current.x) }
        if let y { result.y += min(yRange.upperBound, max(yRange.lowerBound, y)) - Int(current.y) }
        return result
    }

    func translated(_ element: LabelElement, dx: CGFloat, dy: CGFloat) -> LabelElement {
        let point = position(of: element)
        return positioned(element, x: dx == 0 ? nil : Int(point.x + dx.rounded()),
                          y: dy == 0 ? nil : Int(point.y + dy.rounded()))
    }

    func measure(_ element: LabelElement) -> CGRect? {
        let anchor = element.anchor(on: roll)
        switch element.content {
        case .line, .image:
            let size = CGSize(width: element.width, height: element.height)
            return CGRect(origin: CGPoint(x: (anchor.x - size.width / 2).rounded(),
                                          y: (anchor.y - size.height / 2).rounded()), size: size)
        case .text(let text):
            guard !text.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            // Misma tipografía, contorno y redondeo que LabelRenderer.draw,
            // sin reservar un mapa de bits por cada muestra del puntero.
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text.value, attributes: [
                .init(kCTFontAttributeName as String): LabelRenderer.font(text),
                .init(kCTKernAttributeName as String): text.spacing
            ]))
            let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            let x: CGFloat = switch text.alignment {
            case .left: ink.minX
            case .center: ink.midX
            case .right: ink.maxX
            }
            let height = CGFloat(roll.size.height)
            return CGRect(x: (anchor.x - x).rounded() + ink.minX,
                          y: height - (height - anchor.y - ink.midY).rounded() - ink.maxY,
                          width: ink.width, height: ink.height)
        }
    }

    /// Los centros siguen la calibración. Los bordes son los del mapa de
    /// bits imprimible y se redondean hacia adentro para no recortar glifos.
    public func aligned(_ element: LabelElement, to alignment: EditorAlignment) -> LabelElement {
        let anchor = element.anchor(on: roll)
        let box: CGRect
        if case .text = element.content {
            box = measure(element) ?? CGRect(origin: anchor, size: .zero)
        } else {
            // Con medidas impares conservamos el medio píxel hasta decidir
            // el borde. Así no se alterna entre -1 y +1 al repetir la acción.
            let size = CGSize(width: element.width, height: element.height)
            box = CGRect(origin: CGPoint(x: anchor.x - size.width / 2, y: anchor.y - size.height / 2), size: size)
        }
        switch alignment {
        case .left: return translated(element, dx: -floor(box.minX), dy: 0)
        case .horizontalCenter:
            let x: CGFloat
            if case .text(let text) = element.content, text.alignment != .center {
                x = (anchor.x + center.x - box.midX).rounded()
            } else {
                x = center.x
            }
            return translated(element, dx: x - anchor.x, dy: 0)
        case .right: return translated(element, dx: CGFloat(roll.size.width) - ceil(box.maxX), dy: 0)
        case .top: return translated(element, dx: 0, dy: -floor(box.minY))
        case .verticalCenter: return translated(element, dx: 0, dy: center.y - anchor.y)
        case .bottom: return translated(element, dx: 0, dy: CGFloat(roll.size.height) - ceil(box.maxY))
        }
    }

    /// Cambiar el ancla de escritura debe dejar el texto en el mismo lugar.
    public func anchored(_ element: LabelElement, at alignment: LabelText.Alignment) -> LabelElement {
        guard case .text(var text) = element.content, text.alignment != alignment else { return element }
        var result = element
        text.alignment = alignment
        result.content = .text(text)
        guard let box = measure(element) else { return result }
        let target: CGFloat = switch alignment {
        case .left: box.minX
        case .center: box.midX
        case .right: box.maxX
        }
        return translated(result, dx: target - element.anchor(on: roll).x, dy: 0)
    }

    /// Un único cálculo para los campos de medidas y los tiradores de imagen.
    public func sized(_ element: LabelElement, width: Int? = nil, height: Int? = nil,
                      aspectRatio: CGFloat? = nil) -> LabelElement {
        var result = element
        let maxWidth = roll.size.width, maxHeight = roll.size.height
        if let ratio = aspectRatio, ratio.isFinite, ratio > 0 {
            let preferredWidth = width.map { CGFloat($0) } ?? CGFloat(height ?? element.height) * ratio
            let w = max(0, min(preferredWidth, CGFloat(maxWidth), CGFloat(maxHeight) * ratio))
            result.width = max(1, Int(w.rounded()))
            result.height = max(1, Int((w / ratio).rounded()))
        } else {
            if let width { result.width = min(maxWidth, max(1, width)) }
            if let height { result.height = min(maxHeight, max(1, height)) }
        }
        return result
    }

    /// Recupera las medidas del archivo sin decodificar ni modificar sus píxeles.
    /// Esto permite volver al tamaño de módulo original de un QR o código de barras.
    public func nativeImageSize(_ element: LabelElement) -> LabelElement? {
        guard case .image(let data) = element.content,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = metadata[kCGImagePropertyPixelWidth] as? Int,
              let height = metadata[kCGImagePropertyPixelHeight] as? Int,
              (1...roll.size.width).contains(width), (1...roll.size.height).contains(height)
        else { return nil }
        return sized(element, width: width, height: height)
    }
}
