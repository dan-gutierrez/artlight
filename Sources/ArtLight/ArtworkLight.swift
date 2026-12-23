import Foundation

#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The light a piece of artwork gives off: three colours read from a picture,
/// for a glow behind a title or a heading.
///
/// - `glow`: the most characteristic vivid colour of the picture, brought to
///   a lightness that reads as light on a dark screen (OKLCH lightness
///   0.62...0.74) with its chroma capped so it never looks neon.
/// - `second`: a different hue from the same picture when there is one (more
///   than 40 degrees away), else a lighter version of the glow.
/// - `deep`: the glow's hue at lightness 0.16...0.20, dark enough to sit behind
///   text. It clears 4.5:1 against both `#FFF5E7` (primary ink) and `#C4B4A5`
///   (secondary ink); the reader enforces that.
/// - `isNeutral`: the picture has no colour worth taking (black and white art,
///   a plain white cover, a black frame). Then `glow` is a soft warm grey.
///
/// The read is deterministic: the same pixels give the same answer on every
/// run (no random seeding, no dictionary iteration order). The pixel work is
/// plain arrays and a 40 by 40 sample, so a 640-pixel image reads quickly. No
/// UIKit: it takes a `CGImage`, and the part that does the thinking takes
/// plain `RGB` pixels.
public struct ArtworkLight: Equatable, Sendable {
    public typealias RGB = ArtworkPalette.RGB

    public var glow: RGB
    public var second: RGB
    public var deep: RGB
    public var isNeutral: Bool

    public init(glow: RGB, second: RGB, deep: RGB, isNeutral: Bool) {
        self.glow = glow
        self.second = second
        self.deep = deep
        self.isNeutral = isNeutral
    }

    // MARK: The numbers

    /// Edge length the picture is reduced to before it is read.
    public static let sampleSize = 40
    /// OKLCH lightness the glow is brought into.
    public static let glowLightness: ClosedRange<Double> = 0.62...0.74
    /// OKLCH lightness of the deep colour.
    public static let deepLightness: ClosedRange<Double> = 0.16...0.20
    /// The glow's chroma never exceeds this: past it a colour starts to look
    /// like a highlighter.
    public static let maxGlowChroma = 0.15
    /// Hue distance (degrees) beyond which a colour counts as a different hue.
    public static let differentHue = 40.0
    /// The two inks the deep colour must hold 4.5:1 against.
    public static let primaryInk = RGB(red: 1, green: 0xF5 / 255.0, blue: 0xE7 / 255.0)
    public static let secondaryInk = RGB(red: 0xC4 / 255.0, green: 0xB4 / 255.0, blue: 0xA5 / 255.0)
    /// The soft warm grey a neutral picture glows with.
    public static let neutralGlow = fromOKLCH(lightness: 0.66, chroma: 0.014, hue: 70)

    // MARK: Reading

    #if canImport(CoreGraphics)
    /// The light of a picture, or nil when the picture cannot be read (no
    /// pixels, no drawing context).
    public static func read(from image: CGImage) -> ArtworkLight? {
        let pixels = samplePixels(from: image)
        guard !pixels.isEmpty else { return nil }
        return light(fromPixels: pixels)
    }

    /// The picture reduced to `sampleSize` squared opaque sRGB pixels. Fully
    /// transparent pixels are left out. The reduction squeezes the picture to a
    /// square, which is fine for colour: only the proportions of colour matter.
    static func samplePixels(from image: CGImage) -> [RGB] {
        let n = sampleSize
        guard image.width > 0, image.height > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: n * n * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let drew: Bool = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8,
                bytesPerRow: n * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drew else { return [] }
        var out = [RGB]()
        out.reserveCapacity(n * n)
        var i = 0
        while i < buffer.count {
            let a = Double(buffer[i + 3]) / 255
            if a > 0.03 {
                out.append(RGB(red: Double(buffer[i]) / 255 / a,
                               green: Double(buffer[i + 1]) / 255 / a,
                               blue: Double(buffer[i + 2]) / 255 / a))
            }
            i += 4
        }
        return out
    }
    #endif

    /// The light of a set of pixels. Nil only for an empty set.
    public static func light(fromPixels pixels: [RGB]) -> ArtworkLight? {
        guard !pixels.isEmpty else { return nil }

        // 1. To OKLab, dropping what carries no colour: near-black (letterbox
        // bars, a dark frame) and near-white (a white cover, a white border).
        var kept = [Lab]()
        kept.reserveCapacity(pixels.count)
        for p in pixels {
            let lab = Lab(p)
            if lab.l < nearBlack { continue }
            if lab.l > nearWhite && lab.chroma < 0.04 { continue }
            kept.append(lab)
        }
        // Too little left to speak for the picture (under 4 percent): neutral.
        guard kept.count >= Swift.max(8, pixels.count / 25) else { return neutral() }

        // 2. The most characteristic vivid colour.
        let chromatic = kept.filter { $0.chroma >= vividFloor }
        guard chromatic.count >= Swift.max(6, kept.count / 20),
              let first = characteristic(of: chromatic) else { return neutral() }

        let glow = glowColour(first)

        // 3. A different hue, if the picture has one with enough area.
        let others = chromatic.filter { hueDistance($0.hue, first.hue) > differentHue }
        let secondColour: RGB
        if others.count >= Swift.max(8, kept.count / 25),
           let other = characteristic(of: others) {
            secondColour = glowColour(other)
        } else {
            secondColour = lighter(first)
        }

        return ArtworkLight(glow: glow, second: secondColour,
                            deep: deepColour(hue: first.hue, chroma: first.chroma),
                            isNeutral: false)
    }

    /// Converts an sRGB colour to OKLCH: lightness 0...1, chroma, hue degrees.
    public static func oklch(_ c: RGB) -> (lightness: Double, chroma: Double, hue: Double) {
        let lab = Lab(c)
        return (lab.l, lab.chroma, lab.hue)
    }

    // MARK: Constants of the read

    /// Below this OKLab lightness a pixel is a bar or a shadow, not colour.
    private static let nearBlack = 0.20
    /// Above this lightness, and without chroma, a pixel is paper.
    private static let nearWhite = 0.96
    /// A pixel needs this much chroma to count as colour at all.
    private static let vividFloor = 0.04

    // MARK: Colour spaces

    /// One pixel in OKLab with its chroma and hue.
    private struct Lab {
        var l: Double, a: Double, b: Double
        var chroma: Double { (a * a + b * b).squareRoot() }
        var hue: Double {
            var h = atan2(b, a) * 180 / .pi
            if h < 0 { h += 360 }
            return h
        }

        init(l: Double, a: Double, b: Double) {
            self.l = l; self.a = a; self.b = b
        }

        init(_ c: RGB) {
            let r = linearise(c.red), g = linearise(c.green), bl = linearise(c.blue)
            let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * bl)
            let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * bl)
            let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * bl)
            self.l = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
            self.a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
            self.b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        }
    }

    private static func linearise(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func encode(_ c: Double) -> Double {
        c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055
    }

    /// Linear sRGB of an OKLCH colour (may fall outside 0...1).
    private static func linearRGB(lightness l: Double, chroma c: Double, hue h: Double)
        -> (r: Double, g: Double, b: Double) {
        let rad = h * .pi / 180
        let a = c * cos(rad), b = c * sin(rad)
        let l_ = l + 0.3963377774 * a + 0.2158037573 * b
        let m_ = l - 0.1055613458 * a - 0.0638541728 * b
        let s_ = l - 0.0894841775 * a - 1.2914855480 * b
        let lc = l_ * l_ * l_, mc = m_ * m_ * m_, sc = s_ * s_ * s_
        return (4.0767416621 * lc - 3.3077115913 * mc + 0.2309699292 * sc,
                -1.2684380046 * lc + 2.6097574011 * mc - 0.3413193965 * sc,
                -0.0041960863 * lc - 0.7034186147 * mc + 1.7076147010 * sc)
    }

    private static func inGamut(_ c: (r: Double, g: Double, b: Double)) -> Bool {
        let lo = -0.0005, hi = 1.0005
        return c.r >= lo && c.r <= hi && c.g >= lo && c.g <= hi && c.b >= lo && c.b <= hi
    }

    /// An OKLCH colour as sRGB. A colour outside the sRGB gamut keeps its
    /// lightness and hue and gives up chroma until it fits.
    static func fromOKLCH(lightness: Double, chroma: Double, hue: Double) -> RGB {
        var c = Swift.max(chroma, 0)
        var rgb = linearRGB(lightness: lightness, chroma: c, hue: hue)
        if !inGamut(rgb) {
            var lo = 0.0, hi = c
            for _ in 0..<14 {
                let mid = (lo + hi) / 2
                if inGamut(linearRGB(lightness: lightness, chroma: mid, hue: hue)) { lo = mid } else { hi = mid }
            }
            c = lo
            rgb = linearRGB(lightness: lightness, chroma: c, hue: hue)
        }
        func out(_ v: Double) -> Double { encode(Swift.min(Swift.max(v, 0), 1)) }
        return RGB(red: out(rgb.r), green: out(rgb.g), blue: out(rgb.b))
    }

    // MARK: Picking the colour

    /// The characteristic colour of a set of chromatic pixels: where the colour
    /// is both plentiful and vivid. Pixels are binned in OKLab (cells 0.05 wide
    /// in a and b, 0.125 in lightness), each bin scored `area * chroma^1.5`, and
    /// the best bin names a hue; the answer is then smoothed over every pixel
    /// within 30 degrees of that hue, so a gradient is not split between cells.
    /// Bins are ranked by key, never by dictionary order, so a tie is settled
    /// the same way every run.
    private static func characteristic(of pixels: [Lab]) -> (hue: Double, chroma: Double, l: Double)? {
        guard !pixels.isEmpty else { return nil }
        struct Bin { var n = 0.0, chroma = 0.0, sa = 0.0, sb = 0.0 }
        var bins: [Int: Bin] = [:]
        bins.reserveCapacity(64)
        for p in pixels {
            let ia = Int((p.a / 0.05).rounded(.down)) + 20
            let ib = Int((p.b / 0.05).rounded(.down)) + 20
            let il = Int((p.l / 0.125).rounded(.down))
            let key = (ia * 64 + ib) * 16 + il
            var bin = bins[key] ?? Bin()
            bin.n += 1
            bin.chroma += p.chroma
            bin.sa += p.a
            bin.sb += p.b
            bins[key] = bin
        }
        var bestKey = Int.max
        var bestScore = -1.0
        var bestHue = 0.0
        for key in bins.keys.sorted() {
            let bin = bins[key]!
            let area = bin.n / Double(pixels.count)
            let c = bin.chroma / bin.n
            let score = area * pow(c, 1.5)
            if score > bestScore {
                bestScore = score
                bestKey = key
                var h = atan2(bin.sb, bin.sa) * 180 / .pi
                if h < 0 { h += 360 }
                bestHue = h
            }
        }
        guard bestKey != Int.max else { return nil }

        // Smooth over the neighbourhood of that hue.
        var wsum = 0.0, sa = 0.0, sb = 0.0, chromaSum = 0.0, lSum = 0.0, count = 0.0
        for p in pixels where hueDistance(p.hue, bestHue) <= 30 {
            let w = p.chroma
            wsum += w
            sa += p.a * w
            sb += p.b * w
            chromaSum += p.chroma * w
            lSum += p.l
            count += 1
        }
        guard wsum > 0, count > 0 else { return nil }
        var h = atan2(sb, sa) * 180 / .pi
        if h < 0 { h += 360 }
        return (h, chromaSum / wsum, lSum / count)
    }

    private static func hueDistance(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360)
        return d > 180 ? 360 - d : d
    }

    /// The glow for a characteristic colour: lightness into the glow range,
    /// chroma capped, fitted to sRGB.
    private static func glowColour(_ c: (hue: Double, chroma: Double, l: Double)) -> RGB {
        let l = Swift.min(Swift.max(c.l, glowLightness.lowerBound), glowLightness.upperBound)
        return fromOKLCH(lightness: l, chroma: Swift.min(c.chroma, maxGlowChroma), hue: c.hue)
    }

    /// A lighter glow of the same hue, for a picture with one hue only.
    private static func lighter(_ c: (hue: Double, chroma: Double, l: Double)) -> RGB {
        let base = Swift.min(Swift.max(c.l, glowLightness.lowerBound), glowLightness.upperBound)
        return fromOKLCH(lightness: Swift.min(base + 0.10, 0.86),
                         chroma: Swift.min(c.chroma, maxGlowChroma) * 0.85, hue: c.hue)
    }

    /// The deep colour: the glow's hue at lightness 0.16...0.20, made darker
    /// (never lighter than 0.20) until it holds 4.5:1 against both inks. The
    /// loop is the guarantee.
    private static func deepColour(hue: Double, chroma: Double) -> RGB {
        let c = Swift.min(chroma * 0.45, 0.06)
        var l = 0.18
        var out = fromOKLCH(lightness: l, chroma: c, hue: hue)
        while l > deepLightness.lowerBound, !holds(out) {
            l -= 0.005
            out = fromOKLCH(lightness: l, chroma: c, hue: hue)
        }
        if !holds(out) { out = fromOKLCH(lightness: deepLightness.lowerBound, chroma: 0, hue: hue) }
        return out
    }

    private static func holds(_ c: RGB) -> Bool {
        ArtworkPalette.contrastRatio(c, primaryInk) >= 4.5
            && ArtworkPalette.contrastRatio(c, secondaryInk) >= 4.5
    }

    private static func neutral() -> ArtworkLight {
        ArtworkLight(glow: neutralGlow,
                     second: fromOKLCH(lightness: 0.76, chroma: 0.012, hue: 70),
                     deep: deepColour(hue: 70, chroma: 0.02),
                     isNeutral: true)
    }
}
