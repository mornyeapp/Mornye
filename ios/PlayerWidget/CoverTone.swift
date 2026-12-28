import ImageIO
import SwiftUI

/// The color a cover lends to the widgets and Live Activities, and the tones
/// of a card made from it.
struct CoverTone: Codable, Hashable {
    var hue: Double
    var saturation: Double

    /// The teal of the app's icon, where there is no cover.
    static let app = CoverTone(hue: 0.511, saturation: 0.5)
    static let coverSample = 40

    init(hue: Double, saturation: Double) {
        self.hue = hue
        self.saturation = saturation
    }

    init(red: Double, green: Double, blue: Double) {
        let high = max(red, green, blue), low = min(red, green, blue), span = high - low
        let light = (high + low) / 2
        guard span > 0.001 else { self.init(hue: 0, saturation: 0); return }
        let turn = high == red ? (green - blue) / span : high == green ? (blue - red) / span + 2 : (red - green) / span + 4
        self.init(hue: (turn / 6 + 1).truncatingRemainder(dividingBy: 1), saturation: span / (1 - abs(2 * light - 1)))
    }

    /// The app sends its colors as 0xAARRGGBB.
    init(argb value: UInt32) {
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }

    /// The most lively color of the cover, not its average, which is often gray.
    init?(_ image: CGImage) {
        let side = Self.coverSample
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var sums = [(weight: Double, red: Double, green: Double, blue: Double)](repeating: (0, 0, 0, 0), count: 24)
        for at in stride(from: 0, to: pixels.count, by: 4) {
            let red = Double(pixels[at]) / 255, green = Double(pixels[at + 1]) / 255, blue = Double(pixels[at + 2]) / 255
            let tone = CoverTone(red: red, green: green, blue: blue)
            let light = (max(red, green, blue) + min(red, green, blue)) / 2
            let weight = tone.saturation * tone.saturation * (1 - abs(light - 0.5))
            let slot = min(23, Int(tone.hue * 24))
            sums[slot].weight += weight
            sums[slot].red += red * weight
            sums[slot].green += green * weight
            sums[slot].blue += blue * weight
        }
        guard let best = sums.max(by: { $0.weight < $1.weight }), best.weight > Double(side * side) * 0.004 else {
            self.init(hue: 0, saturation: 0)
            return
        }
        self.init(red: best.red / best.weight, green: best.green / best.weight, blue: best.blue / best.weight)
    }

    init?(_ picture: Data) {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: Self.coverSample * 2,
        ]
        guard let source = CGImageSourceCreateWithData(picture as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        self.init(image)
    }

    func card(dark: Bool) -> Color { dark ? color(within(0, 0.40), 0.17) : color(within(0.3, 0.75), 0.89) }
    func text(dark: Bool) -> Color { dark ? color(within(0, 0.3), 0.95) : color(within(0, 0.35), 0.11) }
    func quiet(dark: Bool) -> Color { dark ? color(within(0, 0.22), 0.77) : color(within(0, 0.22), 0.31) }
    func accent(dark: Bool) -> Color { dark ? color(within(0.35, 0.75), 0.80) : color(within(0.3, 0.6), 0.34) }
    func onAccent(dark: Bool) -> Color { dark ? color(within(0, 0.55), 0.15) : .white }
    func tonal(dark: Bool) -> Color { dark ? color(within(0, 0.38), 0.28) : color(within(0.3, 0.6), 0.81) }

    /// The clear color of a line on a dark card, as six hex digits.
    var lively: String {
        let value = rgb(within(0.45, 0.85), 0.66)
        return [value.red, value.green, value.blue].map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
    }

    /// The lightest shade that is no brighter than `most`, for white words on it.
    func deep(_ most: Double, saturation limit: Double = 0.6, from lightest: Double = 0.5) -> Shade {
        let strength = min(saturation * 0.9, limit)
        var light = lightest
        while light > 0.05, Shade(rgb(strength, light)).luminance > most { light -= 0.004 }
        return Shade(rgb(strength, light))
    }

    /// The quiet words on `shade`: a light tint with a contrast of 4.8 to 1.
    func pale(on shade: Shade) -> Shade {
        let strength = min(saturation * 0.8, 0.62), least = 4.8 * (shade.luminance + 0.05) - 0.05
        var light = 0.8
        while light < 1, Shade(rgb(strength, light)).luminance < least { light += 0.004 }
        return Shade(rgb(strength, min(1, light)))
    }

    /// A gray cover stays gray.
    private func within(_ least: Double, _ most: Double) -> Double {
        saturation < 0.06 ? saturation : min(max(saturation, least), most)
    }

    private func rgb(_ saturation: Double, _ light: Double) -> (red: Double, green: Double, blue: Double) {
        func channel(_ offset: Double) -> Double {
            let k = (offset + hue * 12).truncatingRemainder(dividingBy: 12)
            return light - saturation * min(light, 1 - light) * max(-1, min(k - 3, 9 - k, 1))
        }
        return (channel(0), channel(8), channel(4))
    }

    private func color(_ saturation: Double, _ light: Double) -> Color {
        Shade(rgb(saturation, light)).color
    }

    /// One color made from the tone.
    struct Shade {
        let red: Double
        let green: Double
        let blue: Double

        init(_ value: (red: Double, green: Double, blue: Double)) { (red, green, blue) = value }

        var color: Color { Color(red: red, green: green, blue: blue) }

        /// As the contrast rules for the web define it.
        var luminance: Double {
            func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }
    }
}

extension Color {
    /// "e07a4f"; nil for anything else.
    init?(hex: String) {
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}
