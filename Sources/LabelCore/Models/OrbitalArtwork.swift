import CoreGraphics
import Foundation

/// Original one-bit artwork. Each image is independent of the editable lettering.
enum OrbitalArtwork {
    static let planet = image(width: 84, height: 80) { x, y in
        let dx = x - 42, dy = y - 40
        let angle = 0.49
        let u = cos(angle) * dx - sin(angle) * dy
        let v = sin(angle) * dx + cos(angle) * dy
        let distance = hypot(u, v)

        // Only the front arc crosses the disk. Leave a white gap on either side of the ring.
        if distance > 26 || v > 0 {
            if hypot(u / 45, v / 11.3) <= 1 && hypot(u / 39.7, v / 6.6) >= 1 { return true }
            if v > 0 && hypot(u / 48, v / 13.8) < 1 && hypot(u / 36.4, v / 4.1) > 1 { return false }
        }
        if distance <= 26 {
            if distance < 23.1 && hypot(dx - 7, dy - 6) > 24.5 && u < 20 { return false }
            return !star(x - 48, y - 30, 6) && hypot(x - 37, y - 30) >= 1.55
        }
        return star(x - 11, y - 19, 7.6) || star(x - 71, y - 62, 7.3)
            || star(x - 61, y - 8, 4.3) || star(x - 23, y - 71, 3.8)
            || hypot(x - 22.5, y - 7.5) < 2 || hypot(x - 4, y - 32) < 1.55
            || hypot(x - 54, y - 72) < 1.8 || hypot(x - 79.5, y - 48.5) < 1.75
    }

    static let phases = image(width: 66, height: 12) { x, y in
        let index = Int(x + 2) / 14
        let dx = x - 5 - Double(14 * index)
        let dy = y - 6
        guard hypot(dx, dy) < 5.1 else { return false }
        switch index {
        case 0: return hypot(dx - 3.3, dy) > 5.1
        case 1: return dx < 0
        case 2: return true
        case 3: return dx > 0
        default: return hypot(dx + 3.3, dy) > 5.1
        }
    }

    private static func star(_ x: Double, _ y: Double, _ radius: Double) -> Bool {
        pow(max(0, abs(x) - 0.5) / radius, 0.51) + pow(max(0, abs(y) - 0.5) / (radius * 1.25), 0.51) < 1.04
    }

    private static func image(width: Int, height: Int, isBlack: (Double, Double) -> Bool) -> Data? {
        var pixels = [UInt8](repeating: 255, count: width * height)
        for y in 0..<height {
            for x in 0..<width where isBlack(Double(x) + 0.5, Double(y) + 0.5) { pixels[y * width + x] = 0 }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8,
                                  bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        return try? LabelRenderer.png(image)
    }
}
