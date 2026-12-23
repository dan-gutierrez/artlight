import Foundation

#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(ImageIO)
import ImageIO
#endif
#if canImport(SwiftUI)
import SwiftUI
#endif

// MARK: - Theme

/// A full, contrast-checked palette derived from one piece of artwork.
///
/// `base`, `elevated` and `shadow` are each guaranteed to clear
/// `ArtworkPalette.minimumTextContrast` against `onBase`, and `accent` clears
/// `ArtworkPalette.minimumAccentContrast` against `base`. That guarantee is
/// the point: a tint chosen only for prettiness can turn a screen unreadable
/// on pale, dark or neon pictures.
public struct ArtworkTheme: Equatable, Sendable {
    /// The vividness-weighted pick, after saturation ×1.1 / brightness ×0.85.
    /// Not safe to paint behind text on its own; use `base`.
    public let seed: ArtworkPalette.RGB
    /// Backdrop tint: `seed` darkened until white text clears WCAG AA on it.
    public let base: ArtworkPalette.RGB
    /// One rung up the elevation ladder: cards and chips sitting on `base`.
    public let elevated: ArtworkPalette.RGB
    /// The deep end of a backdrop gradient.
    public let shadow: ArtworkPalette.RGB
    /// An accent lifted off `base` far enough to be seen as a control.
    public let accent: ArtworkPalette.RGB
    /// The text colour the contrast guarantee is stated against (white).
    public let onBase: ArtworkPalette.RGB
    /// Achieved contrast ratio of `onBase` against `base`.
    /// Always ≥ `ArtworkPalette.minimumTextContrast`.
    public let contrast: Double
}

// MARK: - Palette

/// Vividness-weighted artwork colour, plus a theme generated from it with
/// guaranteed accessible contrast.
///
/// Two halves, both pure math, both portable:
///
/// 1. **Seed pick.** k-means the picture, then score every cluster
///    `4.92·chroma + 1.41·darkness + 0.79·area`. Vividness outweighs area
///    roughly 6:1, so a small saturated element beats a large dull field,
///    which is the case a plain average gets wrong: an average-derived tint
///    reads muddy. Ties go to the darker cluster. Near-black and near-white
///    clusters are rejected outright in favour of a neutral grey. The winner
///    is then pushed 10% more saturated and 15% darker for contrast against
///    white text.
///
/// 2. **Theme generation.** The seed is clamped until every colour the theme
///    hands out meets a stated WCAG ratio, so a tinted screen cannot become
///    unreadable no matter what the picture looks like.
///
/// The core takes `[RGB]` and returns `[RGB]`, so iOS, tvOS and the test
/// bundle all run identical code. Platform entry points (`CGImage`, image
/// `Data`) are thin wrappers at the bottom of this file.
public enum ArtworkPalette {

    // MARK: Published heuristic weights

    /// Weight on cluster chroma. The dominant term by design.
    public static let chromaWeight = 4.92
    /// Weight on cluster darkness. How ties break.
    public static let darknessWeight = 1.41
    /// Weight on the share of the picture a cluster occupies.
    public static let areaWeight = 0.79

    /// Saturation multiplier applied to the winning cluster.
    public static let saturationBoost = 1.10
    /// Brightness multiplier applied to the winning cluster.
    public static let brightnessScale = 0.85

    // MARK: Contrast guarantees

    /// WCAG AA for body text. `base`, `elevated` and `shadow` all clear this
    /// against `onBase`.
    public static let minimumTextContrast = 4.5
    /// WCAG AA for graphical objects and large text. The `accent` guarantee.
    public static let minimumAccentContrast = 3.0

    // MARK: Black/white rejection

    /// A cluster this close to grey counts as achromatic.
    public static let achromaticChromaCeiling = 0.08
    /// Achromatic and below this luma counts as black and is rejected.
    public static let blackLumaFloor = 0.06
    /// Achromatic and above this luma counts as white and is rejected.
    public static let whiteLumaCeiling = 0.94

    /// What black and white degrade to. Never black, never white: a picture
    /// that is genuinely monochrome still gets a usable tint instead of a
    /// backdrop indistinguishable from the page background.
    public static let neutralGrey = RGB(white: 0.45)

    // MARK: Sampling

    /// Default k for the k-means pass.
    ///
    /// Pictures with a large smooth field (a white studio backdrop, a dark
    /// gatefold) spend centroids on gradations of that field. At five
    /// centroids the interesting minority tones get merged into their darker
    /// neighbours; eight keeps them apart.
    public static let defaultClusterCount = 8
    /// Default edge length the picture is downsampled to before clustering.
    /// 48×48 gives 2304 samples, enough to resolve a logo-sized vivid element
    /// and cheap enough to run off the main thread.
    public static let defaultSampleSize = 48
}

// MARK: - RGB

extension ArtworkPalette {

    /// One sRGB colour, components clamped to 0...1.
    public struct RGB: Hashable, Sendable {
        public var red: Double
        public var green: Double
        public var blue: Double

        public init(red: Double, green: Double, blue: Double) {
            self.red   = Swift.min(Swift.max(red, 0), 1)
            self.green = Swift.min(Swift.max(green, 0), 1)
            self.blue  = Swift.min(Swift.max(blue, 0), 1)
        }

        public init(white: Double) {
            self.init(red: white, green: white, blue: white)
        }

        public static let black = RGB(white: 0)
        public static let white = RGB(white: 1)

        // MARK: Derived

        /// HSV chroma: the span between the strongest and weakest channel.
        /// This is the vividness the heuristic weights 4.92×.
        public var chroma: Double {
            Swift.max(red, green, blue) - Swift.min(red, green, blue)
        }

        /// Rec.709 luma on the gamma-encoded channels. Cheap, and only ever
        /// used for ranking and for the black/white cutoffs. The contrast
        /// math uses `relativeLuminance`, which is the linearised version.
        public var luma: Double {
            0.2126 * red + 0.7152 * green + 0.0722 * blue
        }

        /// `1 - luma`. The heuristic's tie-breaker: darker wins. Luma reads
        /// closer to perception than HSV value, where a saturated blue and a
        /// saturated yellow of the same value look equally bright.
        public var darkness: Double { 1 - luma }

        /// WCAG 2.1 relative luminance (channels linearised out of sRGB).
        public var relativeLuminance: Double {
            func linear(_ c: Double) -> Double {
                c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red)
                 + 0.7152 * linear(green)
                 + 0.0722 * linear(blue)
        }

        // MARK: HSB

        public var hsb: (hue: Double, saturation: Double, brightness: Double) {
            let maxC = Swift.max(red, green, blue)
            let minC = Swift.min(red, green, blue)
            let delta = maxC - minC
            var hue = 0.0
            if delta > 0 {
                if maxC == red {
                    hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
                } else if maxC == green {
                    hue = (blue - red) / delta + 2
                } else {
                    hue = (red - green) / delta + 4
                }
                hue /= 6
                if hue < 0 { hue += 1 }
            }
            return (hue, maxC == 0 ? 0 : delta / maxC, maxC)
        }

        public static func hsb(hue: Double,
                               saturation: Double,
                               brightness: Double) -> RGB {
            let s = Swift.min(Swift.max(saturation, 0), 1)
            let v = Swift.min(Swift.max(brightness, 0), 1)
            if s <= 0 { return RGB(white: v) }
            var h = hue.truncatingRemainder(dividingBy: 1)
            if h < 0 { h += 1 }
            let sector = h * 6
            let i = Int(sector) % 6
            let f = sector - Double(Int(sector))
            let p = v * (1 - s)
            let q = v * (1 - s * f)
            let t = v * (1 - s * (1 - f))
            switch i {
            case 0:  return RGB(red: v, green: t, blue: p)
            case 1:  return RGB(red: q, green: v, blue: p)
            case 2:  return RGB(red: p, green: v, blue: t)
            case 3:  return RGB(red: p, green: q, blue: v)
            case 4:  return RGB(red: t, green: p, blue: v)
            default: return RGB(red: v, green: p, blue: q)
            }
        }

        /// Linear blend toward `other`. `mixed(with: .black, amount: t)` is a
        /// pure brightness scale: hue and HSV saturation survive it exactly,
        /// which is why the contrast clamp darkens this way rather than in HSB.
        public func mixed(with other: RGB, amount t: Double) -> RGB {
            let k = Swift.min(Swift.max(t, 0), 1)
            return RGB(red: red + (other.red - red) * k,
                       green: green + (other.green - green) * k,
                       blue: blue + (other.blue - blue) * k)
        }

        /// Squared Euclidean distance in RGB. The k-means metric.
        public func distanceSquared(to other: RGB) -> Double {
            let dr = red - other.red, dg = green - other.green, db = blue - other.blue
            return dr * dr + dg * dg + db * db
        }
    }
}

// MARK: - Clusters

extension ArtworkPalette {

    /// One k-means cluster: its mean colour and the share of the picture it
    /// covers.
    public struct ColorCluster: Equatable, Sendable {
        public let color: RGB
        /// 0...1 share of the sampled pixels.
        public let area: Double

        public init(color: RGB, area: Double) {
            self.color = color
            self.area = Swift.min(Swift.max(area, 0), 1)
        }

        public var chroma: Double { color.chroma }
        public var darkness: Double { color.darkness }
        public var score: Double { ArtworkPalette.score(self) }

        /// True for the two clusters the heuristic throws away: a near-black
        /// one and a near-white one. Both are achromatic and both make a poor
        /// backdrop: black is indistinguishable from a dark page, white is
        /// unreadable under white text.
        public var isAchromaticExtreme: Bool {
            guard color.chroma < ArtworkPalette.achromaticChromaCeiling else {
                return false
            }
            return color.luma < ArtworkPalette.blackLumaFloor
                || color.luma > ArtworkPalette.whiteLumaCeiling
        }
    }

    /// `4.92·chroma + 1.41·darkness + 0.79·area`.
    public static func score(_ cluster: ColorCluster) -> Double {
        chromaWeight * cluster.color.chroma
      + darknessWeight * cluster.color.darkness
      + areaWeight * cluster.area
    }

    /// k-means over the sampled pixels, returned sorted by score, highest
    /// first.
    ///
    /// Deterministic: k-means++ seeding runs off a fixed LCG, so the same
    /// picture always yields the same palette. A backdrop that shimmers
    /// between two tints across runs is worse than a slightly wrong one.
    public static func clusters(from pixels: [RGB],
                                count k: Int = defaultClusterCount,
                                iterations: Int = 12) -> [ColorCluster] {
        guard !pixels.isEmpty else { return [] }
        let distinct = Set(pixels)
        let kk = Swift.max(1, Swift.min(k, distinct.count))

        var centroids = seedCentroids(pixels, k: kk)
        var assignment = [Int](repeating: 0, count: pixels.count)

        for _ in 0..<iterations {
            var changed = false
            for (i, pixel) in pixels.enumerated() {
                var best = 0
                var bestDistance = Double.greatestFiniteMagnitude
                for (j, c) in centroids.enumerated() {
                    let d = pixel.distanceSquared(to: c)
                    if d < bestDistance { bestDistance = d; best = j }
                }
                if assignment[i] != best { assignment[i] = best; changed = true }
            }

            var sums = [(r: Double, g: Double, b: Double, n: Double)](
                repeating: (0, 0, 0, 0), count: kk)
            for (i, pixel) in pixels.enumerated() {
                let j = assignment[i]
                sums[j].r += pixel.red
                sums[j].g += pixel.green
                sums[j].b += pixel.blue
                sums[j].n += 1
            }
            for j in 0..<kk where sums[j].n > 0 {
                centroids[j] = RGB(red: sums[j].r / sums[j].n,
                                   green: sums[j].g / sums[j].n,
                                   blue: sums[j].b / sums[j].n)
            }
            if !changed { break }
        }

        var counts = [Int](repeating: 0, count: kk)
        for j in assignment { counts[j] += 1 }
        let total = Double(pixels.count)

        let built = (0..<kk).compactMap { j -> ColorCluster? in
            guard counts[j] > 0 else { return nil }
            return ColorCluster(color: centroids[j],
                                area: Double(counts[j]) / total)
        }
        return built.sorted(by: ranks)
    }

    /// Score first; then darker wins, then larger, then a canonical channel
    /// order so exact ties are still deterministic.
    private static func ranks(_ a: ColorCluster, _ b: ColorCluster) -> Bool {
        if a.score != b.score { return a.score > b.score }
        if a.darkness != b.darkness { return a.darkness > b.darkness }
        if a.area != b.area { return a.area > b.area }
        if a.color.red != b.color.red { return a.color.red > b.color.red }
        if a.color.green != b.color.green { return a.color.green > b.color.green }
        return a.color.blue > b.color.blue
    }

    /// k-means++ seeding driven by a fixed-seed LCG.
    private static func seedCentroids(_ pixels: [RGB], k: Int) -> [RGB] {
        var rng = LCG(state: 0x5EED_1CE5_ADD_1E)
        var centroids = [pixels[Int(rng.next() * Double(pixels.count)) % pixels.count]]
        var distances = pixels.map { $0.distanceSquared(to: centroids[0]) }

        while centroids.count < k {
            let total = distances.reduce(0, +)
            if total <= 0 {
                // Every remaining pixel is already a centroid; pad and stop.
                centroids.append(pixels[centroids.count % pixels.count])
            } else {
                var target = rng.next() * total
                var picked = pixels.count - 1
                for (i, d) in distances.enumerated() {
                    target -= d
                    if target <= 0 { picked = i; break }
                }
                centroids.append(pixels[picked])
            }
            let latest = centroids[centroids.count - 1]
            for i in 0..<distances.count {
                distances[i] = Swift.min(distances[i],
                                         pixels[i].distanceSquared(to: latest))
            }
        }
        return centroids
    }

    /// Deterministic 64-bit LCG. Reproducible palettes matter more here than
    /// statistical quality.
    private struct LCG {
        var state: UInt64
        mutating func next() -> Double {
            state = 6364136223846793005 &* state &+ 1442695040888963407
            return Double(state >> 11) * (1.0 / 9007199254740992.0)
        }
    }
}

// MARK: - Seed

extension ArtworkPalette {

    /// The vividness-weighted pick for a picture, adjusted for contrast
    /// (saturation ×1.1, brightness ×0.85).
    public static func seed(from pixels: [RGB],
                            clusterCount: Int = defaultClusterCount) -> RGB {
        seed(fromClusters: clusters(from: pixels, count: clusterCount))
    }

    /// Same pick, when the clusters are already in hand.
    public static func seed(fromClusters all: [ColorCluster]) -> RGB {
        // Black and white never win; they degrade to grey.
        let candidates = all.filter { !$0.isAchromaticExtreme }
        guard let winner = candidates.first else { return adjusted(neutralGrey) }
        return adjusted(winner.color)
    }

    /// Saturation ×1.1, brightness ×0.85. Fits the cluster colour to sRGB
    /// and pushes it slightly deeper and richer than the pixels it came from.
    public static func adjusted(_ color: RGB) -> RGB {
        let (h, s, b) = color.hsb
        return RGB.hsb(hue: h,
                       saturation: s * saturationBoost,
                       brightness: b * brightnessScale)
    }
}

// MARK: - Contrast

extension ArtworkPalette {

    /// WCAG 2.1 contrast ratio, 1...21.
    public static func contrastRatio(_ a: RGB, _ b: RGB) -> Double {
        let la = a.relativeLuminance, lb = b.relativeLuminance
        let hi = Swift.max(la, lb), lo = Swift.min(la, lb)
        return (hi + 0.05) / (lo + 0.05)
    }

    /// Darkens `color` until it clears `target` against `reference`, moving
    /// as little as possible. Mixing toward black is a uniform channel scale,
    /// so hue and HSV saturation survive intact and the tint still reads as
    /// coming from the picture.
    public static func darkened(_ color: RGB,
                                toContrastAtLeast target: Double,
                                against reference: RGB) -> RGB {
        clamped(color, toward: .black, target: target, against: reference)
    }

    /// Lightens `color` until it clears `target` against `reference`.
    public static func lightened(_ color: RGB,
                                 toContrastAtLeast target: Double,
                                 against reference: RGB) -> RGB {
        clamped(color, toward: .white, target: target, against: reference)
    }

    /// Direction chosen automatically: away from the reference. Used for the
    /// surfaces, which are always measured against white text and therefore
    /// always darken.
    ///
    /// This is the half of the system that keeps a tinted screen readable.
    public static func constrained(_ color: RGB,
                                   toContrastAtLeast target: Double,
                                   against reference: RGB) -> RGB {
        reference.relativeLuminance >= color.relativeLuminance
            ? darkened(color, toContrastAtLeast: target, against: reference)
            : lightened(color, toContrastAtLeast: target, against: reference)
    }

    /// Binary search over a linear blend toward `pole`. Contrast is monotonic
    /// along that blend, so 24 steps land within ~1e-7 of the least
    /// destructive colour that satisfies the requirement.
    private static func clamped(_ color: RGB,
                                toward pole: RGB,
                                target: Double,
                                against reference: RGB) -> RGB {
        if contrastRatio(color, reference) >= target { return color }
        // The pole itself can't get there (a mid grey reference caps out
        // around 5.3:1 either way), so hand back the best available rather
        // than a silently unmet promise.
        guard contrastRatio(pole, reference) >= target else {
            let other: RGB = pole == .white ? .black : .white
            return contrastRatio(other, reference) > contrastRatio(pole, reference)
                ? other : pole
        }
        var low = 0.0, high = 1.0
        for _ in 0..<24 {
            let mid = (low + high) / 2
            if contrastRatio(color.mixed(with: pole, amount: mid), reference) >= target {
                high = mid
            } else {
                low = mid
            }
        }
        return color.mixed(with: pole, amount: high)
    }
}

// MARK: - Theme generation

extension ArtworkPalette {

    /// The whole system in one call: cluster, score, reject black/white,
    /// adjust, then clamp every derived colour until it is provably readable.
    public static func theme(from pixels: [RGB],
                             clusterCount: Int = defaultClusterCount) -> ArtworkTheme {
        theme(seed: seed(from: pixels, clusterCount: clusterCount))
    }

    /// Theme generation from an already-chosen seed. Split out so a caller
    /// with its own seed (a user-set accent, a hard-coded fallback) gets the
    /// same contrast guarantees.
    public static func theme(seed: RGB) -> ArtworkTheme {
        let onBase = RGB.white

        let base = darkened(seed,
                            toContrastAtLeast: minimumTextContrast,
                            against: onBase)

        // One rung up the ladder. On a bright seed the contrast clamp pulls
        // this back down toward `base`; that is the guarantee working.
        let elevated = darkened(base.mixed(with: .white, amount: 0.14),
                                toContrastAtLeast: minimumTextContrast,
                                against: onBase)

        // Deep end of a backdrop gradient. Darker than base, so it inherits
        // the guarantee for free, but re-checked rather than assumed.
        let shadow = darkened(base.mixed(with: .black, amount: 0.62),
                              toContrastAtLeast: minimumTextContrast,
                              against: onBase)

        // The accent has to be seen on the backdrop, not read on it: 3:1,
        // WCAG's bar for graphical objects. It keeps the seed's hue and is
        // always lifted, never sunk: a saturated seed can be darker in
        // luminance than the backdrop derived from it (deep reds and blues
        // carry almost no luminance), and "3:1 by being darker" is legible
        // arithmetic and a wrong-looking control.
        var accentStart = seed.chroma < achromaticChromaCeiling
            ? base.mixed(with: .white, amount: 0.45)
            : RGB.hsb(hue: seed.hsb.hue,
                      saturation: Swift.min(seed.hsb.saturation * 1.15, 1),
                      brightness: Swift.max(seed.hsb.brightness, 0.62))
        if accentStart.relativeLuminance <= base.relativeLuminance {
            accentStart = accentStart.mixed(with: .white, amount: 0.5)
        }
        let accent = lightened(accentStart,
                               toContrastAtLeast: minimumAccentContrast,
                               against: base)

        return ArtworkTheme(seed: seed,
                            base: base,
                            elevated: elevated,
                            shadow: shadow,
                            accent: accent,
                            onBase: onBase,
                            contrast: contrastRatio(onBase, base))
    }

    /// What an unreadable, missing or fully transparent picture gets. Grey,
    /// never black: a missing tint still looks deliberate.
    public static var fallbackTheme: ArtworkTheme {
        theme(seed: adjusted(neutralGrey))
    }
}

// MARK: - Core Graphics entry points

#if canImport(CoreGraphics)
extension ArtworkPalette {

    /// Downsamples a picture to `sampleSize` squared and returns its opaque
    /// pixels.
    ///
    /// The downsample is the point: clustering a 1000×1000 picture is
    /// needless work, and averaging into 48×48 buckets first also denoises
    /// JPEG artefacts that would otherwise show up as their own cluster.
    public static func pixels(from image: CGImage,
                              sampleSize: Int = defaultSampleSize) -> [RGB] {
        let n = Swift.min(Swift.max(sampleSize, 8), 256)
        var buffer = [UInt8](repeating: 0, count: n * n * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue

        let drew: Bool = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress,
                                          width: n, height: n,
                                          bitsPerComponent: 8,
                                          bytesPerRow: n * 4,
                                          space: space,
                                          bitmapInfo: info) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drew else { return [] }

        var out = [RGB]()
        out.reserveCapacity(n * n)
        for i in stride(from: 0, to: buffer.count, by: 4) {
            let a = Double(buffer[i + 3]) / 255
            guard a > 0.03 else { continue }   // transparent padding, not colour
            out.append(RGB(red: Double(buffer[i]) / 255 / a,
                           green: Double(buffer[i + 1]) / 255 / a,
                           blue: Double(buffer[i + 2]) / 255 / a))
        }
        return out
    }

    /// Vividness-weighted, contrast-guaranteed theme for a picture.
    public static func theme(from image: CGImage,
                             clusterCount: Int = defaultClusterCount,
                             sampleSize: Int = defaultSampleSize) -> ArtworkTheme {
        let sampled = pixels(from: image, sampleSize: sampleSize)
        return sampled.isEmpty ? fallbackTheme
                               : theme(from: sampled, clusterCount: clusterCount)
    }
}
#endif

#if canImport(ImageIO)
extension ArtworkPalette {
    /// Theme straight from encoded image bytes: the one-call path for any
    /// caller holding a downloaded picture.
    public static func theme(fromImageData data: Data,
                             clusterCount: Int = defaultClusterCount,
                             sampleSize: Int = defaultSampleSize) -> ArtworkTheme? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        return theme(from: image, clusterCount: clusterCount, sampleSize: sampleSize)
    }
}
#endif

// MARK: - SwiftUI bridge

#if canImport(SwiftUI)
extension Color {
    /// Bridges a palette colour into SwiftUI without unpacking components.
    public init(_ rgb: ArtworkPalette.RGB) {
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: 1)
    }
}
#endif
