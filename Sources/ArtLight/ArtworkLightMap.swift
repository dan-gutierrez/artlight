import Foundation

#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(Accelerate)
import Accelerate
#endif

/// The page behind a picture: the picture hung where the page shows it as an
/// area lamp, a small grid of the light it throws on every part of the page.
///
/// Every cell of the page adds up the light of every part of the picture, near
/// parts most, in linear light, so there are no stripes, bands or grey corners.
/// Exposure is set per picture; chroma is levelled by the picture's measured
/// strength; a warm light loses its colour as it dims, so gold and red end in
/// charcoal, never in wine (`coal`); a picture with almost no colour is read
/// as black and white and gets ink light; a pale picture asks its poster for
/// hues. A picture with a real cool half lights its page with that half, not
/// with the brown its warm half would end as (`coolWeights`), and red that is
/// only violet and orange added up is not shown (`seam`).
///
/// Plain arrays, no UIKit, deterministic (the dither that stops banding is
/// seeded). The grid is the light before blur and dither; `makeCGImage` blurs
/// and dithers it for the screen.
public struct ArtworkLightMap: Equatable, Sendable {
    public let width: Int
    public let height: Int
    /// sRGB, 3 bytes per cell (red, green, blue), row by row from the top left.
    public let bytes: [UInt8]
    /// Linear light, 3 floats per cell, as solved (before the byte rounding).
    public let linear: [Float]
    /// The page the cells light, in points.
    public let page: CGSize
    /// The picture has no colour worth taking (black and white art, a plain
    /// cover): the map is then ink light, never a tint.
    public let isNeutral: Bool

    init(width: Int, height: Int, linear: [Float], page: CGSize, isNeutral: Bool) {
        precondition(linear.count == width * height * 3)
        self.width = width
        self.height = height
        self.linear = linear
        self.page = page
        self.isNeutral = isNeutral
        var out = [UInt8](repeating: 0, count: linear.count)
        for i in 0..<linear.count { out[i] = UInt8((OK.srgb(Double(linear[i])) * 255).rounded()) }
        self.bytes = out
    }

    // MARK: The numbers

    /// Dim ink (ink at 80 percent) reads 4.5:1 over light up to this relative
    /// luminance and fails at .125. Text over a lit page that is not under it
    /// is full ink.
    public static let dimTextLimit = 0.105

    /// What the page is: its size, where the picture hangs on it, and the
    /// numbers of `room()`. A caller moves `rect` to where the picture hangs.
    public struct Look: Hashable, Sendable {
        /// Dimming below the stage: from y, to y, and the light that is left.
        public struct Dock: Hashable, Sendable {
            public var from: Double
            public var to: Double
            public var level: Double
            public init(from: Double, to: Double, level: Double = 0.66) {
                self.from = from; self.to = to; self.level = level
            }
        }
        /// The page, in points.
        public var size: CGSize
        /// Where the picture hangs on it.
        public var rect: CGRect
        /// Luminance of the brightest cell.
        public var cap: Double
        /// How far the light reaches past the picture, as a part of the long side.
        public var reach: Double
        /// The light that is left far from the picture.
        public var floor: Double
        /// The strongest chroma/lightness the page may take.
        public var sat: Double
        /// The lamp's softness (part of the long side) and its fall-off power.
        public var r: Double
        public var p: Double
        public var dock: Dock?
        /// Cells on the long side.
        public var grid: Int

        public init(size: CGSize, rect: CGRect, cap: Double = 0.058, reach: Double = 0.18,
                    floor: Double = 0.07, sat: Double = 0.42, r: Double = 0.10, p: Double = 1.4,
                    dock: Dock? = nil, grid: Int = 96) {
            self.size = size; self.rect = rect; self.cap = cap; self.reach = reach
            self.floor = floor; self.sat = sat; self.r = r; self.p = p; self.dock = dock; self.grid = grid
        }

        /// The same page with the picture hung somewhere else.
        public func hanging(at rect: CGRect) -> Look {
            var l = self; l.rect = rect; return l
        }

        /// The same page with other dimming below the stage.
        public func withDock(_ dock: Dock?) -> Look {
            var l = self; l.dock = dock; return l
        }

        static let tvSize = CGSize(width: 1920, height: 1080)
        static let phoneSize = CGSize(width: 402, height: 874)

        /// Television sized page. The art hangs at the right.
        public static let tv = Look(size: tvSize, rect: CGRect(x: 560, y: 0, width: 1360, height: 765),
                                    dock: Dock(from: 520, to: 680))
        /// Phone sized page. A 16:9 picture hangs from y 0, centred on its subject.
        public static let phone = Look(size: phoneSize, rect: CGRect(x: -250, y: -26, width: 903, height: 508),
                                       reach: 0.34, floor: 0.10, dock: Dock(from: 430, to: 540))
        /// A wider page on the television preset, the stage reaching further down.
        public static let film = tv.hanging(at: CGRect(x: 330, y: 0, width: 1590, height: 894))
            .withDock(Dock(from: 900, to: 1080))
        /// A square cover at the top right of the television page.
        public static let tvMusic = Look(size: tvSize, rect: CGRect(x: 1140, y: 96, width: 680, height: 680),
                                         cap: 0.125, reach: 0.34, floor: 0.10, sat: 0.44, r: 0.06, p: 2.0)
        /// A square cover near the top of the phone page.
        public static let phoneMusic = Look(size: phoneSize, rect: CGRect(x: 20, y: 126, width: 362, height: 362),
                                            cap: 0.125, reach: 0.60, floor: 0.20, sat: 0.44, r: 0.06, p: 2.0)
        /// A square picture above the centre of the phone page.
        public static let dj = Look(size: phoneSize, rect: CGRect(x: -40, y: -260, width: 480, height: 480),
                                    cap: 0.060, reach: 0.42, floor: 0.12, sat: 0.36, r: 0.11, p: 2.0,
                                    dock: Dock(from: 300, to: 420))
        /// A small tile lit by a small square picture.
        public static let mood = Look(size: CGSize(width: 176, height: 90),
                                      rect: CGRect(x: 108, y: 14, width: 56, height: 56),
                                      cap: 0.115, reach: 0.45, floor: 0.30, sat: 0.34, r: 0.14, p: 1.6, grid: 48)
    }

    // MARK: Reading

    /// The cell at a position as an sRGB colour.
    public func rgb(x: Int, y: Int) -> ArtworkPalette.RGB {
        let i = (y * width + x) * 3
        return ArtworkPalette.RGB(red: Double(bytes[i]) / 255,
                                  green: Double(bytes[i + 1]) / 255,
                                  blue: Double(bytes[i + 2]) / 255)
    }

    /// Every cell, row by row.
    public var cells: [ArtworkPalette.RGB] {
        var out = [ArtworkPalette.RGB]()
        out.reserveCapacity(width * height)
        for y in 0..<height { for x in 0..<width { out.append(rgb(x: x, y: y)) } }
        return out
    }

    /// Relative luminance of a cell, from the solved light.
    public func luminance(x: Int, y: Int) -> Double {
        let i = (y * width + x) * 3
        return OK.lum(Double(linear[i]), Double(linear[i + 1]), Double(linear[i + 2]))
    }

    /// Whether dim ink (ink at 80 percent) reads 4.5:1 over every cell that
    /// touches `rect` (in page points): all are under `dimTextLimit`.
    public func allowsDimText(in rect: CGRect) -> Bool {
        guard page.width > 0, page.height > 0, width > 0, height > 0 else { return false }
        let cw = Double(page.width) / Double(width), ch = Double(page.height) / Double(height)
        let x0 = Swift.max(0, Int((Double(rect.minX) / cw).rounded(.down)))
        let x1 = Swift.min(width - 1, Int((Double(rect.maxX) / cw).rounded(.up)) - 1)
        let y0 = Swift.max(0, Int((Double(rect.minY) / ch).rounded(.down)))
        let y1 = Swift.min(height - 1, Int((Double(rect.maxY) / ch).rounded(.up)) - 1)
        guard x0 <= x1, y0 <= y1 else { return true }
        for y in y0...y1 { for x in x0...x1 where luminance(x: x, y: y) > Self.dimTextLimit { return false } }
        return true
    }

    // MARK: Building from plain pixels

    /// A picture as three channels of 0...1 sRGB, row by row.
    public struct Pixels: Sendable {
        public var width: Int
        public var height: Int
        public var red: [Double]
        public var green: [Double]
        public var blue: [Double]
        public init(width: Int, height: Int, red: [Double], green: [Double], blue: [Double]) {
            self.width = width; self.height = height
            self.red = red; self.green = green; self.blue = blue
        }
        var isValid: Bool {
            width > 0 && height > 0 && red.count == width * height && green.count == red.count && blue.count == red.count
        }
    }

    /// The light of a picture on a page. A pale picture asks its `poster` for
    /// hues. Nil when the picture or the look is unusable.
    public static func room(pixels p: Pixels, look: Look, poster: Pixels? = nil) -> ArtworkLightMap? {
        guard p.isValid, poster?.isValid ?? true, look.size.width > 0, look.size.height > 0,
              look.rect.width > 0, look.rect.height > 0, look.grid > 0 else { return nil }
        let long = Double(Swift.max(look.size.width, look.size.height))
        let u = long / Double(look.grid)
        let gw = Swift.max(1, Int((Double(look.size.width) / u).rounded(.toNearestOrEven)))
        let gh = Swift.max(1, Int((Double(look.size.height) / u).rounded(.toNearestOrEven)))
        let aspect = Double(p.width) / Double(p.height)
        let (nw, nh) = aspect >= 1
            ? (32, Swift.max(4, Int((32 / aspect).rounded(.toNearestOrEven))))
            : (Int((32 * aspect).rounded(.toNearestOrEven)), 32)
        var s = stats(p, nw, nh)
        var k0 = strength(p)
        if let poster, k0 < 0.075, strength(poster) > 0.09 {
            // A pale picture asks its poster: its hue, at the picture's lightness.
            let q = stats(poster, nw, nh)
            var a = [[Double]](repeating: [Double](repeating: 0, count: nw * nh), count: 3)
            for i in 0..<(nw * nh) {
                let ch = Swift.max((q.lab.a[i] * q.lab.a[i] + q.lab.b[i] * q.lab.b[i]).squareRoot(), 1e-4)
                let k = 0.13 * s.lab.l[i] / ch
                let (r, g, b) = OK.unlab(s.lab.l[i], q.lab.a[i] * k * 0.8 + s.lab.a[i] * 0.2,
                                         q.lab.b[i] * k * 0.8 + s.lab.b[i] * 0.2)
                a[0][i] = Swift.max(r, 0); a[1][i] = Swift.max(g, 0); a[2][i] = Swift.max(b, 0)
            }
            s = Stats(lin: a)
            k0 = Swift.min(strength(poster), 0.09)
        }
        let mono = k0 < 0.028
        let full = interp(k0, [0.03, 0.10, 0.25], [0.06, 0.34, look.sat])

        // The lamps: one per cell of the picture, where the page shows it.
        let x0 = Double(look.rect.minX), y0 = Double(look.rect.minY)
        let rw = Double(look.rect.width), rh = Double(look.rect.height)
        let ns = nw * nh
        var sx = [Float](repeating: 0, count: ns), sy = sx
        var e = [[Float]](repeating: [Float](repeating: 0, count: ns), count: 3)
        for j in 0..<ns {
            sx[j] = Float(x0 + (Double(j % nw) + 0.5) / Double(nw) * rw)
            sy[j] = Float(y0 + (Double(j / nw) + 0.5) / Double(nh) * rh)
            let vivid = 1 + 7 * s.chroma[j]                                  // vivid parts count for more
            for c in 0..<3 { e[c][j] = Float(s.lin[c][j] * vivid) }
        }
        let n = gw * gh
        var X = [Double](repeating: 0, count: n), Y = X
        for i in 0..<n {
            X[i] = (Double(i % gw) + 0.5) * u
            Y[i] = (Double(i / gw) + 0.5) * u
        }
        // The colour of the light: the same sum without what `coolWeights` leaves out.
        // Brightness (exposure, t, the luminance solve) keeps using m alone.
        let k = mono ? nil : coolWeights(s)
        let both = lampSum(X: X, Y: Y, sx: sx, sy: sy,
                           e: k.map { k in e + (0..<3).map { c in (0..<ns).map { e[c][$0] * Float(k[$0]) } } } ?? e,
                           soft: look.r * long, p: look.p)
        let m = Array(both[0..<3])
        let g = k == nil ? m : Array(both[3..<6])

        // Exposure: this picture's own 85th percentile. Then fall-off as light does.
        let y = (0..<n).map { OK.lum(m[0][$0], m[1][$0], m[2][$0]) + 1e-6 }
        let expo = percentile(y, 85)
        var t = y.map { 1 - exp(-1.2 * $0 / expo) }
        let tmax = t.max() ?? 1
        for i in 0..<n {
            let dx = Swift.max(0, Swift.max(x0 - X[i], X[i] - x0 - rw))
            let dy = Swift.max(0, Swift.max(y0 - Y[i], Y[i] - y0 - rh))
            let d = (dx * dx + dy * dy).squareRoot() / long
            t[i] = t[i] / tmax * (look.floor + (1 - look.floor) / pow(1 + (d / look.reach) * (d / look.reach), 1.2))
            if let dock = look.dock {                                        // less light below the stage
                let q = Swift.min(Swift.max((Y[i] - dock.from) / (dock.to - dock.from), 0), 1)
                t[i] *= 1 - (1 - dock.level) * q * q * (3 - 2 * q)
            }
        }

        // Hue and chroma of the light.
        var lab = Lab(count: n)
        for i in 0..<n { lab.set(i, OK.labLinear(g[0][i], g[1][i], g[2][i])) }
        var s2 = [Double](repeating: 0, count: n), hue = s2
        for i in 0..<n {
            s2[i] = (lab.a[i] * lab.a[i] + lab.b[i] * lab.b[i]).squareRoot() / Swift.max(lab.l[i], 1e-3)
            hue[i] = atan2(lab.b[i], lab.a[i])
        }
        if mono {
            for i in 0..<n { hue[i] = inkHue * .pi / 180; s2[i] = inkChroma }
        } else {
            let seamed = seamWeight(s)
            if seamed > 0 {
                for i in 0..<n { (hue[i], s2[i]) = seam(hue: hue[i], chroma: s2[i], weight: seamed) }
            }
            let top = percentile(s2, 80)
            for i in 0..<n {
                let (h, c) = coal(hue[i] * 180 / .pi, Swift.min(s2[i] * full / top, full * 1.15), t[i], look.cap)
                hue[i] = h * .pi / 180
                s2[i] = c
            }
        }

        // Solve OKLab lightness so the luminance is exactly cap x t.
        var out = [Float](repeating: 0, count: n * 3)
        for i in 0..<n {
            func col(_ l: Double) -> (Double, Double, Double) {
                let c = OK.unlab(l, l * s2[i] * cos(hue[i]), l * s2[i] * sin(hue[i]))
                return (Swift.max(c.0, 0), Swift.max(c.1, 0), Swift.max(c.2, 0))
            }
            let target = look.cap * t[i]
            var l = cbrt(target)
            for _ in 0..<4 {
                let c = col(l)
                l *= cbrt(target / Swift.max(OK.lum(c.0, c.1, c.2), 1e-6))
            }
            let c = col(l)
            out[i * 3] = Float(c.0); out[i * 3 + 1] = Float(c.1); out[i * 3 + 2] = Float(c.2)
        }
        return ArtworkLightMap(width: gw, height: gh, linear: out, page: look.size, isNeutral: mono)
    }

    /// Hue and chroma/L of ink light, for black and white pictures.
    static let inkHue = 64.0
    static let inkChroma = 0.036

    // MARK: The lamp sum

    /// Every point of the page adds up the light of all parts of the picture:
    /// weight (d^2 + soft^2)^-p, normalised, in linear light. Float throughout;
    /// p = 2 needs no pow, the other powers go through vForce. `e` has three
    /// channels, or six when a second sum is wanted from the same weights.
    static func lampSum(X: [Double], Y: [Double], sx: [Float], sy: [Float], e: [[Float]],
                        soft: Double, p: Double) -> [[Double]] {
        let n = X.count, ns = sx.count
        let r2 = Float(soft * soft)
        let nc = e.count
        var out = [[Double]](repeating: [Double](repeating: 0, count: n), count: nc)
        var q = [Float](repeating: 0, count: ns), w = q, lg = q
        let squared = p == 2
        let negP = Float(-p)
        for i in 0..<n {
            let cx = Float(X[i]), cy = Float(Y[i])
            for j in 0..<ns {
                let dx = cx - sx[j], dy = cy - sy[j]
                q[j] = dx * dx + dy * dy + r2
            }
            if squared {
                for j in 0..<ns { w[j] = 1 / (q[j] * q[j]) }
            } else {
                #if canImport(Accelerate)
                var count = Int32(ns)
                vvlogf(&lg, q, &count)
                for j in 0..<ns { lg[j] *= negP }
                vvexpf(&w, lg, &count)
                #else
                for j in 0..<ns { w[j] = expf(negP * logf(q[j])) }
                #endif
            }
            var sum: Float = 0, a: Float = 0, b: Float = 0, c: Float = 0
            for j in 0..<ns {
                let wj = w[j]
                sum += wj; a += wj * e[0][j]; b += wj * e[1][j]; c += wj * e[2][j]
            }
            out[0][i] = Double(a / sum); out[1][i] = Double(b / sum); out[2][i] = Double(c / sum)
            if nc == 6 {
                var a2: Float = 0, b2: Float = 0, c2: Float = 0
                for j in 0..<ns { let wj = w[j]; a2 += wj * e[3][j]; b2 += wj * e[4][j]; c2 += wj * e[5][j] }
                out[3][i] = Double(a2 / sum); out[4][i] = Double(b2 / sum); out[5][i] = Double(c2 / sum)
            }
        }
        return out
    }

    // MARK: Picture statistics

    /// A picture reduced to cells: linear light, OKLab and chroma.
    struct Stats {
        var lin: [[Double]]
        var lab: Lab
        var chroma: [Double]
        init(lin: [[Double]]) {
            self.lin = lin
            let n = lin[0].count
            var lab = Lab(count: n)
            var c = [Double](repeating: 0, count: n)
            for i in 0..<n {
                lab.set(i, OK.labLinear(lin[0][i], lin[1][i], lin[2][i]))
                c[i] = (lab.a[i] * lab.a[i] + lab.b[i] * lab.b[i]).squareRoot()
            }
            self.lab = lab; self.chroma = c
        }
    }

    /// `stats`: the picture box-reduced to w by h cells, in linear light.
    static func stats(_ p: Pixels, _ w: Int, _ h: Int) -> Stats {
        let ch = boxResize(p, toWidth: w, height: h)
        return Stats(lin: ch.map { $0.map(OK.lin) })
    }

    /// `strength`: how coloured a picture is, the chroma/lightness that a
    /// quarter of its light exceeds.
    static func strength(_ p: Pixels) -> Double {
        let s = stats(p, 96, 54)
        let n = s.chroma.count
        let q = (0..<n).map { s.chroma[$0] / Swift.max(s.lab.l[$0], 1e-3) }
        let w = (0..<n).map { OK.lum(s.lin[0][$0], s.lin[1][$0], s.lin[2][$0]).squareRoot() }
        let order = (0..<n).sorted { q[$0] < q[$1] || (q[$0] == q[$1] && $0 < $1) }
        var cum = [Double](), acc = 0.0
        for i in order { acc += w[i]; cum.append(acc) }
        let target = 0.75 * acc
        let at = cum.firstIndex { $0 >= target } ?? (n - 1)
        return q[order[at]]
    }

    /// `arc`: 1 from hue b to c, falling to 0 at a and d. Degrees; a is in 0..<360.
    /// the others may pass 360. The larger of the value at h and at h + 360.
    static func arc(_ hue: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        var h = hue.truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        return Swift.max(interp(h, [a, b, c, d], [0, 1, 1, 0]), interp(h + 360, [a, b, c, d], [0, 1, 1, 0]))
    }

    /// Linear ramp between two points: 0 up to a, 1 from b.
    static func ramp(_ x: Double, _ a: Double, _ b: Double) -> Double {
        Swift.min(Swift.max((x - a) / (b - a), 0), 1)
    }

    /// Hue (degrees) and chroma/lightness of every cell of a picture.
    private static func hues(_ s: Stats) -> (hue: [Double], q: [Double]) {
        let n = s.chroma.count
        return ((0..<n).map { atan2(s.lab.b[$0], s.lab.a[$0]) * 180 / .pi },
                (0..<n).map { s.chroma[$0] / Swift.max(s.lab.l[$0], 0.001) })
    }

    /// `cool`: how much of its colour each part of the picture lights the page
    /// with (1 all, 0 only its brightness), or nil when nothing is left out.
    /// F is the share of the picture's light that is real cool colour (teal to
    /// violet, chroma/lightness from .06, full at .10); from F .13 up the warm
    /// parts give brightness and no colour, under .11 nothing changes.
    static func coolWeights(_ s: Stats) -> [Double]? {
        let (h, q) = hues(s)
        let y = (0..<h.count).map { OK.lum(s.lin[0][$0], s.lin[1][$0], s.lin[2][$0]).squareRoot() }
        var cool = 0.0, all = 0.0
        for i in 0..<h.count {
            cool += y[i] * arc(h[i], 150, 175, 300, 320) * ramp(q[i], 0.06, 0.10)
            all += y[i]
        }
        let kk = ramp(cool / Swift.max(all, 1e-9), 0.11, 0.13)
        if kk == 0 { return nil }
        return (0..<h.count).map { 1 - kk * arc(h[$0], 330, 350, 470, 490) * ramp(q[$0], 0.03, 0.08) }
    }

    /// `seam`, the weight: how much of a picture's colour is both violet and
    /// orange (each at least .06 of it, all of it from .12). Zero for a picture
    /// that is red, or pink and nothing else.
    static func seamWeight(_ s: Stats) -> Double {
        let (h, q) = hues(s)
        var total = 0.0, violet = 0.0, orange = 0.0
        for i in 0..<h.count {
            let w = OK.lum(s.lin[0][i], s.lin[1][i], s.lin[2][i]).squareRoot() * (q[i] > 0.08 ? q[i] : 0)
            total += w
            violet += w * arc(h[i], 205, 225, 338, 352)
            orange += w * arc(h[i], 24, 36, 100, 115)
        }
        let t = Swift.max(total, 1e-9)
        return ramp(Swift.min(violet / t, orange / t), 0.06, 0.12)
    }

    /// `seam`, per cell of the page: where violet and orange add up to crimson
    /// the light keeps to the violet or to the gold and crosses between them
    /// quickly and pale. Hue in radians, chroma/lightness, the weight M > 0.
    static func seam(hue: Double, chroma: Double, weight m: Double) -> (hue: Double, chroma: Double) {
        var d = (hue * 180 / .pi + 180).truncatingRemainder(dividingBy: 360)
        if d < 0 { d += 360 }
        d -= 180
        let inside = d > -75 && d < 60
        var z = Swift.min(Swift.max(1 - abs(d - 20) / 16, 0), 1)
        z = z * z * (3 - 2 * z)
        let out = inside ? d + m * (interp(d, [-75, -50, 10, 30, 60], [-75, -62, -50, 50, 60]) - d) : d
        return (out * .pi / 180, chroma * (1 - 0.5 * m * z))
    }

    /// `coal`: hue (degrees) and chroma/lightness of light of relative
    /// brightness t (0 dim .. 1 bright). A dim warm light loses its colour; it
    /// does not turn to wine. Asked of the hue the light ends at. Orange goes
    /// .9 of the way to burnt gold (hue 52), yellow to gold (62), and up to 10
    /// more as `cap` rises from 0.058 to 0.125. Red, orange and gold lose
    /// chroma as they dim, red to a floor
    /// of .08 and gold to .45, and their hue slides to the ink hue; pink keeps
    /// its hue and only pales. A warm light is never stronger than sRGB can show
    /// at its hue (clipping turned a deep orange back to red). Olive leans
    /// green when dim; every other cool hue is untouched.
    static func coal(_ hue: Double, _ s: Double, _ t: Double, _ cap: Double) -> (hue: Double, chroma: Double) {
        var h = (hue + 90).truncatingRemainder(dividingBy: 360)       // -90..270, so pink runs into red
        if h < 0 { h += 360 }
        h -= 90
        let gold = interp(h, [45, 80], [52, 62]) + interp(cap, [0.058, 0.125], [0, 10])
        h += (gold - h) * interp(h, [30, 38, 84, 100], [0, 1, 1, 0]) * goldWeight
        h += interp(h, [92, 100, 118, 140], [0, 16, 16, 0]) * (1 - t)
        let red = interp(h, [-20, -2, 78, 92], [0, 1, 1, 0])
        let lo = interp(h, [42, 60], [0.08, 0.45])                    // gold keeps more of its colour in the dark
        let f = lo + (1 - lo) * interp(t, [0.15, 0.75], [0, 1])
        let pink = interp(h, [-62, -34, -2, 0], [0, 1, 1, 0])         // pink only pales: turning it would lead through red
        let k = Swift.max(red, pink)
        h += (inkHue - h) * red * pow(1 - f, 1.2) * interp(h, [-8, 2], [0, 1])
        let c = s * (1 - k * (1 - f))
        return (h, c + (Swift.min(c, interp(h, gamut.hues, gamut.chroma)) - c) * red)
    }

    static let goldWeight = 0.9

    /// Largest chroma/lightness sRGB can show at a hue, at any luminance: the
    /// point where one linear channel reaches 0 (`_gamut`). Hues -90...270.
    static let gamut: (hues: [Double], chroma: [Double]) = {
        let hues = (0...360).map { Double($0) - 90 }
        let chroma = hues.map { h -> Double in
            var lo = 0.0, hi = 0.8
            let r = h * .pi / 180
            for _ in 0..<30 {
                let m = (lo + hi) / 2
                let c = OK.unlab(1, m * cos(r), m * sin(r))
                if Swift.min(c.0, c.1, c.2) >= 0 { lo = m } else { hi = m }
            }
            return lo
        }
        return (hues, chroma)
    }()

    /// Piecewise linear interpolation, held at both ends.
    static func interp(_ x: Double, _ xs: [Double], _ ys: [Double]) -> Double {
        if x <= xs[0] { return ys[0] }
        for i in 1..<xs.count where x <= xs[i] {
            let t = (x - xs[i - 1]) / (xs[i] - xs[i - 1])
            return ys[i - 1] + t * (ys[i] - ys[i - 1])
        }
        return ys[ys.count - 1]
    }

    /// Linear-interpolated percentile.
    static func percentile(_ v: [Double], _ q: Double) -> Double {
        let s = v.sorted()
        let pos = q / 100 * Double(s.count - 1)
        let lo = Int(pos.rounded(.down)), hi = Swift.min(lo + 1, s.count - 1)
        return s[lo] + (s[hi] - s[lo]) * (pos - Double(lo))
    }

    // MARK: Colour

    /// OKLab channels, one array each.
    struct Lab {
        var l: [Double], a: [Double], b: [Double]
        init(count: Int) {
            l = [Double](repeating: 0, count: count)
            a = l; b = l
        }
        mutating func set(_ i: Int, _ v: (Double, Double, Double)) { l[i] = v.0; a[i] = v.1; b[i] = v.2 }
    }

    enum OK {
        static func lin(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        static func srgb(_ c: Double) -> Double {
            let v = Swift.min(Swift.max(c, 0), 1)
            return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
        }
        /// OKLab of linear sRGB.
        static func labLinear(_ rl: Double, _ gl: Double, _ bl: Double) -> (Double, Double, Double) {
            let l = cbrt(Swift.max(0.4122214708 * rl + 0.5363325363 * gl + 0.0514459929 * bl, 0))
            let m = cbrt(Swift.max(0.2119034982 * rl + 0.6806995451 * gl + 0.1073969566 * bl, 0))
            let s = cbrt(Swift.max(0.0883024619 * rl + 0.2817188376 * gl + 0.6299787005 * bl, 0))
            return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
        }
        /// Linear sRGB of an OKLab colour (may be outside 0...1).
        static func unlab(_ L: Double, _ a: Double, _ b: Double) -> (Double, Double, Double) {
            let l_ = L + 0.3963377774 * a + 0.2158037573 * b
            let m_ = L - 0.1055613458 * a - 0.0638541728 * b
            let s_ = L - 0.0894841775 * a - 1.2914855480 * b
            let l = l_ * l_ * l_, m = m_ * m_ * m_, s = s_ * s_ * s_
            return (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                    -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
        }
        static func lum(_ r: Double, _ g: Double, _ b: Double) -> Double {
            0.2126 * r + 0.7152 * g + 0.0722 * b
        }
    }

    // MARK: Resampling

    /// Resampling weights for one axis: for each output cell the first input
    /// cell and its weights. `box` is a box filter, otherwise bicubic.
    static func axisWeights(from n: Int, to m: Int, box: Bool) -> [(start: Int, w: [Double])] {
        let scale = Double(n) / Double(m)
        let fscale = Swift.max(scale, 1)
        let support = (box ? 0.5 : 2.0) * fscale
        var out = [(start: Int, w: [Double])]()
        out.reserveCapacity(m)
        for x in 0..<m {
            let center = (Double(x) + 0.5) * scale
            let lo = Swift.max(0, Int(center - support + 0.5))
            let hi = Swift.min(n, Int(center + support + 0.5))
            var w = [Double]()
            for i in lo..<hi {
                let t = (Double(i) - center + 0.5) / fscale
                if box {
                    w.append(t > -0.5 && t <= 0.5 ? 1 : 0)
                } else {
                    let a = -0.5, v = abs(t)
                    w.append(v < 1 ? ((a + 2) * v - (a + 3)) * v * v + 1
                             : v < 2 ? (((v - 5) * v + 8) * v - 4) * a : 0)
                }
            }
            let sum = w.reduce(0, +)
            if sum != 0 { w = w.map { $0 / sum } } else { w = [Double](repeating: 1 / Double(Swift.max(w.count, 1)), count: w.count) }
            out.append((lo, w))
        }
        return out
    }

    /// A channel, resized with the given axis weights; rows then columns.
    static func resize(_ c: [Double], _ w: Int, _ h: Int, _ nw: Int, _ nh: Int,
                       box: Bool, quantise: Bool) -> [Double] {
        let cx = axisWeights(from: w, to: nw, box: box), cy = axisWeights(from: h, to: nh, box: box)
        var tmp = [Double](repeating: 0, count: nw * h)
        for y in 0..<h {
            for x in 0..<nw {
                var acc = 0.0
                for (k, wk) in cx[x].w.enumerated() { acc += wk * c[y * w + cx[x].start + k] }
                tmp[y * nw + x] = quantise ? (acc * 255).rounded() / 255 : acc
            }
        }
        var out = [Double](repeating: 0, count: nw * nh)
        for y in 0..<nh {
            for x in 0..<nw {
                var acc = 0.0
                for (k, wk) in cy[y].w.enumerated() { acc += wk * tmp[(cy[y].start + k) * nw + x] }
                out[y * nw + x] = quantise ? (acc * 255).rounded() / 255 : acc
            }
        }
        return out
    }

    /// The picture reduced to w by h with a box filter, on 8-bit values.
    static func boxResize(_ p: Pixels, toWidth w: Int, height h: Int) -> [[Double]] {
        [p.red, p.green, p.blue].map {
            if p.width == w && p.height == h { return $0 }
            return resize($0, p.width, p.height, w, h, box: true, quantise: true)
        }
    }

    /// A Gaussian blur of one channel, edges held.
    static func soft(_ a: [Float], _ w: Int, _ h: Int, _ r: Double) -> [Float] {
        let n = Swift.max(1, Int(r * 3))
        var k = (-n...n).map { exp(-0.5 * pow(Double($0) / r, 2)) }
        let s = k.reduce(0, +)
        k = k.map { $0 / s }
        var tmp = [Float](repeating: 0, count: a.count)
        for y in 0..<h {
            for x in 0..<w {
                var acc = 0.0
                for t in -n...n { acc += k[t + n] * Double(a[y * w + Swift.min(Swift.max(x + t, 0), w - 1)]) }
                tmp[y * w + x] = Float(acc)
            }
        }
        var out = [Float](repeating: 0, count: a.count)
        for y in 0..<h {
            for x in 0..<w {
                var acc = 0.0
                for t in -n...n { acc += k[t + n] * Double(tmp[Swift.min(Swift.max(y + t, 0), h - 1) * w + x]) }
                out[y * w + x] = Float(acc)
            }
        }
        return out
    }

    // MARK: For the screen

    /// The grid blurred by the long side / 70, grown to `width` by `height`
    /// with a bicubic filter, with a seeded triangular dither of plus or minus
    /// 1.1/255 so large flat areas show no bands. sRGB bytes, four per pixel,
    /// the last one 255.
    public func rendered(width w: Int, height h: Int) -> [UInt8] {
        let n = width * height
        let sigma = Double(Swift.max(width, height)) / 70
        var chans = [[Double]]()
        for c in 0..<3 {
            let flat = (0..<n).map { linear[$0 * 3 + c] }
            let blurred = Self.soft(flat, width, height, sigma)
            chans.append(Self.resize(blurred.map(Double.init), width, height, w, h, box: false, quantise: false))
        }
        var rng: UInt64 = 0x9E37_79B9_7F4A_7C15
        func unit() -> Double {                                   // xorshift64*
            rng ^= rng >> 12; rng ^= rng << 25; rng ^= rng >> 27
            return Double((rng &* 2_685_821_657_736_338_717) >> 11) / Double(1 << 53)
        }
        var out = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<(w * h) {
            for c in 0..<3 {
                let v = OK.srgb(chans[c][i]) * 255 + 1.1 * (unit() + unit() - 1)
                out[i * 4 + c] = UInt8(Swift.min(Swift.max(v.rounded(), 0), 255))
            }
        }
        return out
    }

    #if canImport(CoreGraphics)
    /// The light of a picture on a page, or nil when it cannot be read.
    public static func room(from image: CGImage, look: Look, poster: CGImage? = nil) -> ArtworkLightMap? {
        guard let p = pixels(of: image, maxSide: 640) else { return nil }
        var pp: Pixels?
        if let poster {
            guard let q = pixels(of: poster, maxSide: 640) else { return nil }
            pp = q
        }
        return room(pixels: p, look: look, poster: pp)
    }

    /// The map as an image, blurred and dithered, four pixels to a cell
    /// unless a size is given. Draw it stretched, with high interpolation.
    public func makeCGImage(width w: Int? = nil, height h: Int? = nil) -> CGImage? {
        let iw = w ?? width * 4, ih = h ?? height * 4
        let rgba = rendered(width: iw, height: ih)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(width: iw, height: ih, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: iw * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)
    }

    /// The picture reduced so its longest side is at most `maxSide`, as 0...1
    /// sRGB channels. Transparent pixels count as black.
    static func pixels(of image: CGImage, maxSide: Int) -> Pixels? {
        guard image.width > 0, image.height > 0 else { return nil }
        let scale = Swift.min(1, Double(maxSide) / Double(Swift.max(image.width, image.height)))
        let w = Swift.max(1, Int((Double(image.width) * scale).rounded()))
        let h = Swift.max(1, Int((Double(image.height) * scale).rounded()))
        var buffer = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let drew = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drew else { return nil }
        var r = [Double](repeating: 0, count: w * h), g = r, b = r
        for i in 0..<(w * h) {
            // Premultiplied over black is the colour as drawn: keep it.
            r[i] = Double(buffer[i * 4]) / 255
            g[i] = Double(buffer[i * 4 + 1]) / 255
            b[i] = Double(buffer[i * 4 + 2]) / 255
        }
        return Pixels(width: w, height: h, red: r, green: g, blue: b)
    }
    #endif
}
