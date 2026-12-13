import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct RenderedLabel: Sendable {
    public let bitmap: MonochromeBitmap
    /// Visible glyph or object bounds in the same top-left coordinate system as the bitmap.
    public let bounds: [UUID: CGRect]
    public let clipped: Set<UUID>
    public let touchesRule: Bool
    public let overlappingText: Bool

    public var warning: String? {
        if bitmap.isBlank { return "La etiqueta está en blanco." }
        if !clipped.isEmpty { return "Hay elementos fuera del área de impresión." }
        if touchesRule { return "Hay texto superpuesto con una línea." }
        if overlappingText { return "Hay textos superpuestos." }
        return nil
    }
}

public enum LabelRenderer {
    public static func render(_ document: LabelDocument, roll: RollProfile) throws -> RenderedLabel {
        let width = roll.size.width, height = roll.size.height
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        var bounds: [UUID: CGRect] = [:]
        var clipped = Set<UUID>()
        var textBounds: [CGRect] = []
        var overlappingText = false
        var rules: [CGRect] = []
        var gray = [UInt8](repeating: 255, count: roll.size.pixelCount)
        try gray.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { throw BitmapError.renderFailed }
            context.setFillColor(gray: 0, alpha: 1)
            context.textMatrix = .identity
            for element in document.elements where !element.isHidden {
                let point = element.anchor(on: roll)
                let frame: CGRect
                switch element.content {
                case .text(let style):
                    guard !style.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                    frame = draw(style, at: point, height: CGFloat(height), in: context)
                    if textBounds.contains(where: { frame.intersects($0) }) { overlappingText = true }
                    textBounds.append(frame)
                case .line, .image:
                    frame = CGRect(x: (point.x - CGFloat(element.width) / 2).rounded(),
                                   y: (point.y - CGFloat(element.height) / 2).rounded(),
                                   width: CGFloat(element.width), height: CGFloat(element.height))
                    let rect = CGRect(x: frame.minX, y: CGFloat(height) - frame.maxY,
                                      width: frame.width, height: frame.height)
                    if case .image(let data) = element.content {
                        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                            throw BitmapError.invalidAsset
                        }
                        context.interpolationQuality = .high
                        context.draw(image, in: rect)
                    } else {
                        context.fill(rect)
                        rules.append(frame)
                    }
                }
                bounds[element.id] = frame
                if !canvas.contains(frame) { clipped.insert(element.id) }
            }
            context.flush()
        }
        let bitmap = try MonochromeBitmap(gray: gray, size: roll.size, threshold: roll.threshold)
        let overlap = textBounds.contains { text in rules.contains { text.intersects($0) } }
        return RenderedLabel(bitmap: bitmap, bounds: bounds, clipped: clipped, touchesRule: overlap,
                             overlappingText: overlappingText)
    }

    static func font(_ text: LabelText) -> CTFont {
        let size = CGFloat(text.size)
        let weight: NSFont.Weight = switch text.weight {
        case .regular: .regular
        case .medium: .medium
        case .bold: .bold
        }
        switch text.family {
        case .sans:
            return CTFontCreateWithName(text.weight.rawValue as CFString, size, nil)
        case .serif:
            let name = switch text.weight {
            case .regular: "Baskerville"
            case .medium: "Baskerville-SemiBold"
            case .bold: "Baskerville-Bold"
            }
            return CTFontCreateWithName(name as CFString, size, nil)
        case .mono:
            return NSFont.monospacedSystemFont(ofSize: size, weight: weight) as CTFont
        case .rounded:
            let system = NSFont.systemFont(ofSize: size, weight: weight)
            let rounded = system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) }
            return (rounded ?? system) as CTFont
        }
    }

    private static func draw(_ text: LabelText, at anchor: CGPoint, height: CGFloat, in context: CGContext) -> CGRect {
        let attributes: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font(text),
            .init(kCTKernAttributeName as String): text.spacing,
            .init(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text.value, attributes: attributes))
        let glyphs = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let xOffset: CGFloat = switch text.alignment {
        case .left: glyphs.minX
        case .center: glyphs.midX
        case .right: glyphs.maxX
        }
        let baseline = CGPoint(x: (anchor.x - xOffset).rounded(), y: (height - anchor.y - glyphs.midY).rounded())
        context.textPosition = baseline
        CTLineDraw(line, context)
        return CGRect(x: baseline.x + glyphs.minX, y: height - baseline.y - glyphs.maxY,
                      width: glyphs.width, height: glyphs.height)
    }

    /// Normalize orientation and bound the stored asset without losing alpha.
    public static func importImage(from url: URL, size: CanvasSize) throws -> LabelElement {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(912, size.width, size.height),
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw BitmapError.invalidAsset
        }
        let scale = min(1, Double(size.width - 16) / Double(image.width), Double(size.height - 24) / Double(image.height))
        return LabelElement(.image(try png(image)), width: max(1, Int((Double(image.width) * scale).rounded())),
                            height: max(1, Int((Double(image.height) * scale).rounded())))
    }

    static func png(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw BitmapError.renderFailed }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw BitmapError.renderFailed }
        return data as Data
    }
}

extension MonochromeBitmap {
    public func image() throws -> CGImage {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: size.width, height: size.height, bitsPerComponent: 8, bitsPerPixel: 8,
                                  bytesPerRow: size.width, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw BitmapError.renderFailed }
        return image
    }

    public func png() throws -> Data { try LabelRenderer.png(image()) }
}
