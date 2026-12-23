import XCTest
import CoreGraphics
@testable import ArtLight

final class ArtworkLightMapTests: XCTestCase {
    typealias RGB = ArtworkPalette.RGB
    typealias Look = ArtworkLightMap.Look

    // MARK: Pictures

    private func pixels(_ w: Int, _ h: Int, _ f: (Int, Int) -> (Double, Double, Double)) -> ArtworkLightMap.Pixels {
        var r = [Double](), g = [Double](), b = [Double]()
        for y in 0..<h { for x in 0..<w { let c = f(x, y); r.append(c.0); g.append(c.1); b.append(c.2) } }
        return .init(width: w, height: h, red: r, green: g, blue: b)
    }
    private func hex(_ v: UInt32) -> (Double, Double, Double) {
        (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
    private func solid(_ v: UInt32, _ w: Int = 160, _ h: Int = 90) -> ArtworkLightMap.Pixels {
        pixels(w, h) { _, _ in hex(v) }
    }
    /// A deterministic pseudo-random picture (a linear congruential generator).
    private func synthetic(_ seed: UInt64, square: Bool = false) -> ArtworkLightMap.Pixels {
        var s = seed &* 6364136223846793005 &+ 1442695040888963407
        func next() -> Double {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            return Double(s >> 33) / Double(1 << 31)
        }
        let blobs = (0..<5).map { _ in (next(), next(), 0.1 + next() * 0.5, next(), next(), next()) }
        let bright = 0.3 + next() * 0.7
        return pixels(square ? 64 : 128, square ? 64 : 72) { x, y in
            let u = Double(x) / 64, v = Double(y) / 64
            var r = 0.0, g = 0.0, b = 0.0, wsum = 0.0001
            for blob in blobs {
                let d = ((u - blob.0) * (u - blob.0) + (v - blob.1) * (v - blob.1)).squareRoot()
                let w = exp(-d * d / (blob.2 * blob.2))
                r += w * blob.3; g += w * blob.4; b += w * blob.5; wsum += w
            }
            return (min(1, r / wsum * bright * 1.4), min(1, g / wsum * bright * 1.4), min(1, b / wsum * bright * 1.4))
        }
    }

    private static let presets: [(String, Look)] = [
        ("tv", .tv), ("phone", .phone), ("film", .film), ("tvMusic", .tvMusic),
        ("phoneMusic", .phoneMusic), ("dj", .dj), ("mood", .mood)]

    /// Ink at 80 percent over a cell, as drawn.
    private func dimInk(over c: RGB) -> RGB {
        let i = ArtworkLight.primaryInk
        return RGB(red: i.red * 0.8 + c.red * 0.2, green: i.green * 0.8 + c.green * 0.2, blue: i.blue * 0.8 + c.blue * 0.2)
    }

    private func worstContrast(_ m: ArtworkLightMap, dim: Bool) -> Double {
        var worst = 99.0
        for c in m.cells {
            let text = dim ? dimInk(over: c) : ArtworkLight.primaryInk
            worst = min(worst, ArtworkPalette.contrastRatio(c, text))
        }
        return worst
    }

    private func assertReads(_ m: ArtworkLightMap, _ look: String, _ label: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(worstContrast(m, dim: false), 4.5, "\(label) on \(look): #FFF5E7", file: file, line: line)
        if ["tv", "phone", "film", "dj"].contains(look) {
            XCTAssertGreaterThanOrEqual(worstContrast(m, dim: true), 4.5, "\(label) on \(look): dim ink", file: file, line: line)
        }
    }

    private func oklch(_ c: RGB) -> (l: Double, c: Double, h: Double) {
        let o = ArtworkLight.oklch(c)
        return (o.lightness, o.chroma, o.hue)
    }

    // MARK: Fixtures shared with the web version

    private struct Fixtures: Decodable {
        struct Number: Decodable {
            let values: [Double]
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let list = try? c.decode([Double].self) { values = list } else { values = [try c.decode(Double.self)] }
            }
        }
        struct Case: Decodable {
            let name: String
            let picture: String
            let poster: String?
            let page: String
            let size: [Double]
            let rect: [Double]
            let params: [String: Number]
            let grid: [Int]
            let isNeutral: Bool
            let points: [[Double]]
        }
        struct Rendered: Decodable {
            let name: String
            let picture: String
            let page: String
            let width: Int
            let height: Int
            let grid: [Int]
            let points: [[Int]]
        }
        let tolerance: Double
        let pictures: [String: String]
        let cases: [Case]
        let rendered: [Rendered]
    }

    private func fixtures() throws -> Fixtures {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/light-room.json")
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    private func picture(_ b64: String) throws -> ArtworkLightMap.Pixels {
        let d = try XCTUnwrap(Data(base64Encoded: b64))
        XCTAssertEqual(d.count, 32 * 18 * 3)
        return pixels(32, 18) { x, y in
            let i = (y * 32 + x) * 3
            return (Double(d[i]) / 255, Double(d[i + 1]) / 255, Double(d[i + 2]) / 255)
        }
    }

    private func look(_ c: Fixtures.Case) -> Look {
        let p = c.params
        return Look(size: CGSize(width: c.size[0], height: c.size[1]),
                    rect: CGRect(x: c.rect[0], y: c.rect[1], width: c.rect[2], height: c.rect[3]),
                    cap: p["cap"]?.values[0] ?? 0.058, reach: p["reach"]?.values[0] ?? 0.18,
                    floor: p["floor"]?.values[0] ?? 0.07, sat: p["sat"]?.values[0] ?? 0.42,
                    r: p["r"]?.values[0] ?? 0.10, p: p["p"]?.values[0] ?? 1.4,
                    dock: p["dock"].map { Look.Dock(from: $0.values[0], to: $0.values[1], level: $0.values[2]) },
                    grid: Int(p["grid"]?.values[0] ?? 96))
    }

    /// The Swift version agrees with the numbers written into `fixtures/light-room.json`.
    func testSwiftMatchesSharedFixtures() throws {
        let f = try fixtures()
        for c in f.cases {
            let map = try XCTUnwrap(ArtworkLightMap.room(pixels: picture(f.pictures[c.picture]!),
                                                        look: look(c),
                                                        poster: c.poster.map { try picture(f.pictures[$0]!) }))
            XCTAssertEqual([map.width, map.height], c.grid, c.name)
            XCTAssertEqual(map.isNeutral, c.isNeutral, c.name)
            var worst = 0.0
            for pt in c.points {
                let i = (Int(pt[1]) * map.width + Int(pt[0])) * 3
                for ch in 0..<3 {
                    let mine = ArtworkLightMap.OK.srgb(Double(map.linear[i + ch])) * 255
                    worst = max(worst, abs(mine - pt[2 + ch]))
                }
            }
            XCTAssertLessThanOrEqual(worst, f.tolerance, c.name)
        }
    }

    func testSwiftRenderedMatchesSharedFixtures() throws {
        let f = try fixtures()
        for c in f.rendered {
            let base: Look
            switch c.page {
            case "tv": base = .tv
            case "phoneMusic": base = .phoneMusic
            case "mood": base = .mood
            default: throw XCTSkip("unknown page \(c.page)")
            }
            let map = try XCTUnwrap(ArtworkLightMap.room(pixels: picture(f.pictures[c.picture]!), look: base))
            XCTAssertEqual([map.width, map.height], c.grid, c.name)
            let rgba = map.rendered(width: c.width, height: c.height)
            var worst = 0
            for pt in c.points {
                let i = (pt[1] * c.width + pt[0]) * 4
                for ch in 0..<4 { worst = max(worst, abs(Int(rgba[i + ch]) - pt[2 + ch])) }
            }
            XCTAssertLessThanOrEqual(Double(worst), f.tolerance, c.name)
        }
    }

    // MARK: Contrast

    func testContrastOverEveryCellFor12SyntheticPicturesOnEveryPreset() {
        for (name, look) in Self.presets {
            for seed in 1...12 {
                let m = ArtworkLightMap.room(pixels: synthetic(UInt64(seed), square: seed % 7 == 0), look: look)
                XCTAssertNotNil(m)
                assertReads(m!, name, "seed \(seed)")
            }
        }
    }

    func testNamedPicturesHoldContrast() {
        let two = pixels(160, 90) { x, _ in x < 80 ? hex(0xE02020) : hex(0x2040E0) }
        let named: [(String, ArtworkLightMap.Pixels)] = [
            ("white", solid(0xFFFFFF)), ("black", solid(0x000000)), ("red", solid(0xFF0000)),
            ("yellow", solid(0xFFFF00)), ("two-colour", two), ("grey", solid(0x808080)),
            ("orange", solid(0xFF8800)), ("lime", solid(0xA0FF00))]
        for (name, p) in named {
            for (lname, look) in Self.presets {
                assertReads(ArtworkLightMap.room(pixels: p, look: look)!, lname, name)
            }
        }
    }

    // MARK: Shape, determinism, neutrality

    func testGridSizes() {
        let p = solid(0xFF0000)
        let tv = ArtworkLightMap.room(pixels: p, look: .tv)!
        XCTAssertEqual(tv.width, 96); XCTAssertEqual(tv.height, 54)
        XCTAssertEqual(tv.bytes.count, 96 * 54 * 3)
        let phone = ArtworkLightMap.room(pixels: p, look: .phone)!
        XCTAssertEqual(phone.width, 44); XCTAssertEqual(phone.height, 96)
        let mood = ArtworkLightMap.room(pixels: p, look: .mood)!
        XCTAssertEqual(mood.width, 48); XCTAssertEqual(mood.height, 25)
        XCTAssertNil(ArtworkLightMap.room(pixels: .init(width: 0, height: 0, red: [], green: [], blue: []), look: .tv))
    }

    func testDeterministic() throws {
        let p = synthetic(42)
        for (_, look) in Self.presets {
            XCTAssertEqual(ArtworkLightMap.room(pixels: p, look: look), ArtworkLightMap.room(pixels: p, look: look))
        }
        let m = try XCTUnwrap(ArtworkLightMap.room(pixels: p, look: .tv))
        XCTAssertEqual(m.rendered(width: 96, height: 54), m.rendered(width: 96, height: 54))
    }

    func testBlackAndWhiteArtGivesInkLightNotATint() {
        let grey = pixels(160, 90) { x, y in let v = Double((x * 3 + y) % 255) / 255; return (v, v, v) }
        for (_, look) in Self.presets {
            let m = ArtworkLightMap.room(pixels: grey, look: look)!
            XCTAssertTrue(m.isNeutral)
            for c in m.cells {
                let o = oklch(c)
                XCTAssertLessThan(o.c, 0.02, "ink light is nearly grey")
                if o.c > 0.004 { XCTAssertTrue((20...100).contains(o.h), "warm, not a tint: hue \(o.h)") }
            }
        }
        XCTAssertFalse(ArtworkLightMap.room(pixels: solid(0xFF0000), look: .tv)!.isNeutral)
    }

    /// A pale picture takes its poster's hues; without a coloured poster it stays ink light.
    func testAPalePictureAsksItsPoster() {
        let pale = pixels(160, 90) { _, y in let v = 0.93 - Double(y) / 90 * 0.12; return (v, v * 0.97, v * 0.92) }
        let poster = solid(0x1C7C94)
        XCTAssertTrue(ArtworkLightMap.room(pixels: pale, look: .tv)!.isNeutral)
        let asked = ArtworkLightMap.room(pixels: pale, look: .tv, poster: poster)!
        XCTAssertFalse(asked.isNeutral)
        XCTAssertNotEqual(asked, ArtworkLightMap.room(pixels: pale, look: .tv))
    }

    // MARK: Hue rule

    /// Orange goes to burnt gold (hue 52), yellow to gold (62) in `coal`; 64 allows for byte rounding.
    func testDarkOrangeIsNotBrown() {
        for v: UInt32 in [0xFF8800, 0xFF7A1A, 0xE8650A, 0xFFA040] {
            for look in [Look.tv, .phone] {
                let m = ArtworkLightMap.room(pixels: solid(v), look: look)!
                var checked = 0
                for c in m.cells {
                    let o = oklch(c)
                    guard o.c > 0.03 else { continue }
                    checked += 1
                    XCTAssertLessThan(o.h, 64, "orange \(String(v, radix: 16)) went to hue \(o.h)")
                }
                XCTAssertGreaterThan(checked, 20)
            }
        }
    }

    // MARK: Warm pictures keep their gold

    /// Share of cells with OKLab hue 3 to 45, chroma over lightness above .12 and
    /// luminance under .09: dark red.
    private func darkRedShare(_ m: ArtworkLightMap) -> Double {
        var dark = 0
        for y in 0..<m.height {
            for x in 0..<m.width {
                let o = solvedOKLCH(m, x, y)
                if (3...45).contains(o.hue), o.chroma / max(o.lightness, 1e-6) > 0.12,
                   m.luminance(x: x, y: y) < 0.09 { dark += 1 }
            }
        }
        return Double(dark) / Double(m.width * m.height)
    }

    /// OKLab lightness, chroma and hue of a cell from the solved light.
    private func solvedOKLCH(_ m: ArtworkLightMap, _ x: Int, _ y: Int) -> (lightness: Double, chroma: Double, hue: Double) {
        let i = (y * m.width + x) * 3
        let o = ArtworkLight.oklch(RGB(red: ArtworkLightMap.OK.srgb(Double(m.linear[i])),
                                       green: ArtworkLightMap.OK.srgb(Double(m.linear[i + 1])),
                                       blue: ArtworkLightMap.OK.srgb(Double(m.linear[i + 2]))))
        return (o.lightness, o.chroma, o.hue)
    }

    /// A warm sunset, a gold field and a dark night picture may not end in dark red.
    func testWarmPicturesAreNotDarkRed() throws {
        let f = try fixtures()
        let cases: [(String, Look, Double)] = [("warm", .tv, 0.02), ("gold", .tv, 0.02),
                                               ("night", .tv, 0.25), ("warm", .dj, 0.10)]
        for (name, look, limit) in cases {
            let m = try XCTUnwrap(ArtworkLightMap.room(pixels: picture(try XCTUnwrap(f.pictures[name])), look: look))
            let share = darkRedShare(m)
            XCTAssertLessThan(share, limit, "\(name) is dark red in \(Int(share * 100)) percent of the cells")
        }
    }

    // MARK: Cool half

    /// A teal and blue picture lights its page with its own hue.
    func testTealPictureStaysTeal() throws {
        let f = try fixtures()
        let teal = try picture(try XCTUnwrap(f.pictures["teal"]))
        for (name, look) in [("tv", Look.tv), ("phone", .phone)] {
            let m = try XCTUnwrap(ArtworkLightMap.room(pixels: teal, look: look))
            var lo = 999.0, hi = -999.0
            for y in 0..<m.height {
                for x in 0..<m.width {
                    let o = solvedOKLCH(m, x, y)
                    lo = min(lo, o.hue); hi = max(hi, o.hue)
                    XCTAssertGreaterThan(o.chroma / max(o.lightness, 1e-6), 0.15, "teal on \(name) at \(x), \(y)")
                }
            }
            // Measured 242.7 to 243.3 on both pages.
            XCTAssertGreaterThanOrEqual(lo, 215, "teal on \(name)")
            XCTAssertLessThanOrEqual(hi, 245, "teal on \(name)")
        }
    }

    /// A picture of one warm hue is not touched: no cool half, no violet and orange.
    func testWarmPicturesOfOneHueAreNotChanged() throws {
        let f = try fixtures()
        var all: [(String, ArtworkLightMap.Pixels)] = try ["warm", "gold", "night"].map {
            ($0, try picture(try XCTUnwrap(f.pictures[$0])))
        }
        for v: UInt32 in [0xFF0000, 0xFF8800, 0xFFFF00, 0xE8650A, 0x7A1414, 0xE8A0B0] {
            all.append((String(v, radix: 16), solid(v)))
        }
        for (name, p) in all {
            let s = ArtworkLightMap.stats(p, 32, 18)
            XCTAssertNil(ArtworkLightMap.coolWeights(s), name)
            XCTAssertEqual(ArtworkLightMap.seamWeight(s), 0, name)
        }
    }

    /// A picture that sweeps from orange to violet and back has both rules half on.
    func testHalfPictureHasBothRulesHalfOn() throws {
        let f = try fixtures()
        let s = ArtworkLightMap.stats(try picture(try XCTUnwrap(f.pictures["sweep"])), 32, 18)
        XCTAssertNotNil(ArtworkLightMap.coolWeights(s))
        XCTAssertGreaterThan(ArtworkLightMap.seamWeight(s), 0.5)
        XCTAssertLessThan(ArtworkLightMap.seamWeight(s), 0.8)
    }

    // MARK: Glass rim

    func testRimIsTrueAtAnyWidth() {
        // 172 degrees: 8 degrees off vertical, in points, whatever the shape.
        for (w, h) in [(60.0, 60.0), (360.0, 60.0), (724.0, 60.0), (362.0, 68.0), (60.0, 300.0)] {
            let l = GlassRimLine.unitLine(width: w, height: h, degrees: 172)
            let dx = (l.endX - l.startX) * w, dy = (l.endY - l.startY) * h
            XCTAssertEqual(atan2(dx, dy) * 180 / .pi, 8, accuracy: 0.001, "\(w) by \(h)")
            // As in CSS, the top left corner is at position 0 and the bottom right at 1.
            func position(_ px: Double, _ py: Double) -> Double {
                let vx = (l.endX - l.startX) * w, vy = (l.endY - l.startY) * h
                return ((px - l.startX * w) * vx + (py - l.startY * h) * vy) / (vx * vx + vy * vy)
            }
            XCTAssertEqual(position(0, 0), 0, accuracy: 1e-9, "\(w) by \(h)")
            XCTAssertEqual(position(w, h), 1, accuracy: 1e-9, "\(w) by \(h)")
        }
    }

    // MARK: Dim text over a lit page

    /// The text areas of a music page: title and artist, times, up next.
    private static let musicText: [(String, Look, [CGRect])] = [
        ("phoneMusic", .phoneMusic, [CGRect(x: 20, y: 502, width: 362, height: 80),
                                     CGRect(x: 20, y: 614, width: 362, height: 40),
                                     CGRect(x: 20, y: 740, width: 362, height: 62)]),
        ("tvMusic", .tvMusic, [CGRect(x: 100, y: 196, width: 980, height: 280),
                               CGRect(x: 100, y: 552, width: 880, height: 214),
                               CGRect(x: 100, y: 800, width: 980, height: 60)])]

    func testAllowsDimTextAgreesWithTheCells() {
        XCTAssertEqual(ArtworkLightMap.dimTextLimit, 0.105)
        for seed in 1...20 {
            for (_, look, areas) in Self.musicText {
                let m = ArtworkLightMap.room(pixels: synthetic(UInt64(seed)), look: look)!
                for a in areas {
                    let cw = Double(look.size.width) / Double(m.width), ch = Double(look.size.height) / Double(m.height)
                    var all = true
                    for y in Int(a.minY / ch)...min(m.height - 1, Int((a.maxY / ch).rounded(.up)) - 1) {
                        for x in Int(a.minX / cw)...min(m.width - 1, Int((a.maxX / cw).rounded(.up)) - 1)
                        where m.luminance(x: x, y: y) > ArtworkLightMap.dimTextLimit { all = false }
                    }
                    XCTAssertEqual(m.allowsDimText(in: a), all)
                }
            }
        }
        // Dim ink holds 4.5:1 up to the limit and fails at .125.
        func dim(_ y: Double) -> Double {
            let v = ArtworkLightMap.OK.srgb(y)
            let cell = RGB(red: v, green: v, blue: v)
            return ArtworkPalette.contrastRatio(cell, dimInk(over: cell))
        }
        XCTAssertGreaterThanOrEqual(dim(ArtworkLightMap.dimTextLimit), 4.5)
        XCTAssertLessThan(dim(0.125), 4.5)
    }

    /// In a music room the text areas are either under the dim-text limit or set in
    /// full ink; either way ink holds 4.5:1.
    func testMusicRoomTextIsFullInkWhereDimInkFails() {
        for seed in 1...12 {
            for (_, look, areas) in Self.musicText {
                let m = ArtworkLightMap.room(pixels: synthetic(UInt64(seed)), look: look)!
                for a in areas where !m.allowsDimText(in: a) {
                    XCTAssertGreaterThanOrEqual(worstContrast(m, dim: false), 4.5)
                }
            }
        }
    }

    // MARK: Images

    func testMapIsAnImage() throws {
        let m = ArtworkLightMap.room(pixels: synthetic(9), look: .tv)!
        let img = try XCTUnwrap(m.makeCGImage())
        XCTAssertEqual(img.width, 96 * 4); XCTAssertEqual(img.height, 54 * 4)
        let big = try XCTUnwrap(m.makeCGImage(width: 960, height: 540))
        XCTAssertEqual(big.width, 960)
    }

    private func cgImage(_ w: Int, _ h: Int) throws -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for i in 0..<8 {
            ctx.setFillColor(CGColor(srgbRed: CGFloat(i) / 8, green: 0.4, blue: 1 - CGFloat(i) / 8, alpha: 1))
            ctx.fill(CGRect(x: i * w / 8, y: 0, width: w / 8, height: h))
        }
        return try XCTUnwrap(ctx.makeImage())
    }

    func testReadsACGImage() throws {
        let img = try cgImage(640, 360)
        let m = try XCTUnwrap(ArtworkLightMap.room(from: img, look: .tv))
        assertReads(m, "tv", "cgimage")
        XCTAssertFalse(m.isNeutral)
        XCTAssertNotNil(ArtworkLightMap.room(from: img, look: .phoneMusic, poster: img))
    }
}
