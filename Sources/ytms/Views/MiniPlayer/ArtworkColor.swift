import CoreGraphics
import Foundation
import SwiftUI

/// RGB color in 0...1 sRGB, used to extract a dominant accent from cover artwork and clamp it
/// for WCAG 2.1 non-text contrast (≥ 3:1, or ≥ 4.5:1 under Increase Contrast).
struct ArtworkRGB: Sendable, Equatable {
    let red: Double
    let green: Double
    let blue: Double

    /// WCAG 2.1 relative luminance (0 = black, 1 = white).
    var relativeLuminance: Double {
        0.2126 * Self.linearize(red) + 0.7152 * Self.linearize(green) + 0.0722 * Self.linearize(blue)
    }

    /// WCAG 2.1 contrast ratio against a background of relative luminance `other` (1...21).
    func contrastRatio(against other: Double) -> Double {
        let l1 = max(relativeLuminance, other)
        let l2 = min(relativeLuminance, other)
        return (l1 + 0.05) / (l2 + 0.05)
    }

    /// Adjusts brightness so the color meets `minContrast` against a light or dark surface.
    func accessible(for scheme: ColorScheme, increasedContrast: Bool = false) -> ArtworkRGB {
        let minContrast = increasedContrast ? 4.5 : 3.5
        let surfaceLuminance = scheme == .light ? 1.0 : 0.10
        if contrastRatio(against: surfaceLuminance) >= minContrast { return self }

        // Binary-search a blend toward black (light mode) or white (dark mode) to preserve hue.
        let target: Double = scheme == .light ? 0 : 1
        var low = 0.0
        var high = 1.0
        for _ in 0..<12 {
            let mid = (low + high) / 2
            let candidate = blended(toward: target, amount: mid)
            if candidate.contrastRatio(against: surfaceLuminance) >= minContrast {
                high = mid
            } else {
                low = mid
            }
        }
        return blended(toward: target, amount: high)
    }

    var color: Color { Color(red: red, green: green, blue: blue) }

    private func blended(toward value: Double, amount: Double) -> ArtworkRGB {
        ArtworkRGB(
            red: red + (value - red) * amount,
            green: green + (value - green) * amount,
            blue: blue + (value - blue) * amount
        )
    }

    private static func linearize(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
}

/// Extracts a dominant vibrant color from a `CGImage` by downsampling to 16×16 and bucketing
/// pixels by hue, weighted by saturation so vivid artwork accents beat neutral backgrounds.
enum ArtworkColor {
    /// Fallback when a cover hasn't loaded or has no image.
    static func fallback(for scheme: ColorScheme, increasedContrast: Bool = false) -> Color {
        if scheme == .light {
            return .black.opacity(increasedContrast ? 0.85 : 0.68)
        }
        return .white.opacity(increasedContrast ? 0.98 : 0.92)
    }

    static func dominant(in image: CGImage) -> ArtworkRGB? {
        let size = 16
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let base = buffer.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: size,
                      height: size,
                      bitsPerComponent: 8,
                      bytesPerRow: size * 4,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard drew else { return nil }

        // 12 hue buckets (30° each) + 1 neutral bucket for monochrome artwork.
        struct Bucket {
            var weight = 0.0
            var rSum = 0.0
            var gSum = 0.0
            var bSum = 0.0
        }
        var buckets = [Bucket](repeating: Bucket(), count: 13)

        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[idx + 3]) / 255.0
            guard alpha > 0.2 else { continue }
            let r = Double(pixels[idx]) / 255.0
            let g = Double(pixels[idx + 1]) / 255.0
            let b = Double(pixels[idx + 2]) / 255.0

            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let delta = maxC - minC
            let sat = maxC > 0 ? delta / maxC : 0

            let bucketIndex: Int
            let weight: Double
            if sat < 0.14 || maxC < 0.08 {
                bucketIndex = 12
                weight = 0.15
            } else {
                let hue = hueDegrees(r: r, g: g, b: b, maxC: maxC, delta: delta)
                bucketIndex = min(11, Int(hue / 30.0))
                // Favor saturated, mid-to-bright accents over near-black shadows.
                weight = (0.35 + sat * 1.65) * (0.4 + maxC * 0.6)
            }
            buckets[bucketIndex].weight += weight
            buckets[bucketIndex].rSum += r * weight
            buckets[bucketIndex].gSum += g * weight
            buckets[bucketIndex].bSum += b * weight
        }

        // Prefer the strongest chromatic bucket; fall back to neutral only for monochrome covers.
        let chromaticBest = buckets[0..<12].max { $0.weight < $1.weight }
        let winner = (chromaticBest?.weight ?? 0) > 0.5 ? chromaticBest : buckets[12]
        guard let winner, winner.weight > 0 else { return nil }

        return ArtworkRGB(
            red: min(1, max(0, winner.rSum / winner.weight)),
            green: min(1, max(0, winner.gSum / winner.weight)),
            blue: min(1, max(0, winner.bSum / winner.weight))
        )
    }

    private static func hueDegrees(r: Double, g: Double, b: Double, maxC: Double, delta: Double) -> Double {
        guard delta > 0 else { return 0 }
        let raw: Double
        if maxC == r {
            raw = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
        } else if maxC == g {
            raw = ((b - r) / delta) + 2
        } else {
            raw = ((r - g) / delta) + 4
        }
        let degrees = raw * 60
        return degrees < 0 ? degrees + 360 : degrees
    }
}
