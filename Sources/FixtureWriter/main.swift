import Foundation
import ArtLight

/// Writes `fixtures/light-room.json`: synthetic pictures and the light that
/// `ArtworkLightMap.room()` and `rendered()` produce for them in Swift. The
/// web tests read the same file and must agree within the tolerance it states.
///
/// Run from the package folder: `swift run FixtureWriter`.

// MARK: Pictures

func hsv(_ h: Double, _ s: Double, _ v: Double) -> (Double, Double, Double) {
    let hh = ((h.truncatingRemainder(dividingBy: 1)) + 1).truncatingRemainder(dividingBy: 1) * 6
    let i = Int(hh) % 6
    let f = hh - Double(Int(hh))
    let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
    switch i {
    case 0: return (v, t, p)
    case 1: return (q, v, p)
    case 2: return (p, v, t)
    case 3: return (p, q, v)
    case 4: return (t, p, v)
    default: return (v, p, q)
    }
}

func clamp01(_ v: Double) -> Double { Swift.min(Swift.max(v, 0), 1) }

func makePicture(_ name: String, width w: Int = 32, height h: Int = 18) -> ArtworkLightMap.Pixels {
    var r = [Double](), g = [Double](), b = [Double]()
    for y in 0..<h {
        for x in 0..<w {
            let u = Double(x) / Double(w - 1), v = Double(y) / Double(h - 1)
            var c: (Double, Double, Double)
            switch name {
            case "vivid":
                // A saturated hue sweep with two soft light bands.
                let band = 0.72 + 0.28 * sin((u * 2 + v) * .pi * 2)
                let base = hsv(u * 0.92 + 0.02, 0.95, band)
                c = (base.0, base.1, base.2)
            case "pale":
                let lightness = 0.93 - v * 0.12
                c = (lightness, lightness * 0.97, lightness * 0.92)
            case "bw":
                let n = Double((x * 5 + y * 3) % 29) / 28
                let bars = (x / 4) % 2 == 0 ? 1.0 : 0.55
                let tone = 0.05 + 0.88 * n * bars
                c = (tone, tone, tone)
            case "warm":
                // Orange sky, a yellow disc, a dark warm rim near the bottom.
                let dx = u - 0.68, dy = v - 0.38
                let sun = exp(-(dx * dx + dy * dy) / 0.018)
                let sky = (1 - v) * 0.85 + 0.15
                c = (clamp01(sky * 0.98), clamp01(sky * (0.42 + 0.5 * sun)), clamp01(sky * (0.10 + 0.55 * sun)))
            case "coolHalf":
                // Left half warm orange and red, right half cool teal and blue.
                if x < w / 2 {
                    let k = 0.75 + 0.25 * sin(v * .pi)
                    c = (clamp01(0.86 * k), clamp01((0.38 + 0.25 * (1 - v)) * k), clamp01(0.14 * k))
                } else {
                    let k = 0.7 + 0.3 * sin(u * .pi)
                    c = (clamp01(0.06 * k), clamp01((0.36 + 0.2 * v) * k), clamp01((0.72 + 0.2 * (1 - v)) * k))
                }
            case "oneColor":
                c = (0.90, 0.15, 0.20)
            case "teal":
                // Teal blue with a soft vertical light band.
                let k = 0.72 + 0.28 * sin(v * .pi)
                c = (clamp01(0.09 * k), clamp01(0.33 * k), clamp01(0.41 * k))
            case "split":
                c = x < w / 2 ? (0.88, 0.13, 0.13) : (0.13, 0.25, 0.88)
            case "gold":
                let k = 0.8 + 0.2 * cos(u * .pi)
                c = (clamp01(0.86 * k), clamp01(0.62 * k), clamp01(0.18 * k))
            case "night":
                // A dark warm field with a few bright amber windows.
                let window = (x % 8 == 3 || x % 8 == 4) && (y % 5 == 1 || y % 5 == 2)
                c = window ? (1.0, 0.72, 0.32) : (0.16 + 0.08 * u, 0.07 + 0.04 * v, 0.03 + 0.02 * u)
            case "white":
                c = (1, 1, 1)
            case "black":
                c = (0, 0, 0)
            case "grey":
                let t = 0.12 + 0.74 * u
                c = (t, t, t)
            case "sweep":
                // One smooth sweep from orange through violet back to orange.
                c = hsv(0.07 + u * 0.88, 0.9, 0.75 + 0.25 * sin(v * .pi))
            default:
                c = (0.5, 0.5, 0.5)
            }
            r.append(c.0); g.append(c.1); b.append(c.2)
        }
    }
    return ArtworkLightMap.Pixels(width: w, height: h, red: r, green: g, blue: b)
}

func base64(_ p: ArtworkLightMap.Pixels) -> String {
    var bytes = [UInt8]()
    bytes.reserveCapacity(p.width * p.height * 3)
    for i in 0..<(p.width * p.height) {
        bytes.append(UInt8((p.red[i] * 255).rounded()))
        bytes.append(UInt8((p.green[i] * 255).rounded()))
        bytes.append(UInt8((p.blue[i] * 255).rounded()))
    }
    return Data(bytes).base64EncodedString()
}

// MARK: Looks

typealias Look = ArtworkLightMap.Look

func look(named name: String) -> Look {
    switch name {
    case "tv": return .tv
    case "phone": return .phone
    case "film": return .film
    case "tvMusic": return .tvMusic
    case "phoneMusic": return .phoneMusic
    case "dj": return .dj
    default: return .mood
    }
}

func params(_ l: Look) -> [String: Any] {
    var p: [String: Any] = ["cap": l.cap, "reach": l.reach, "floor": l.floor,
                            "sat": l.sat, "r": l.r, "p": l.p, "grid": l.grid]
    if let d = l.dock { p["dock"] = [d.from, d.to, d.level] }
    return p
}

/// A deterministic spread of cells: corners, edges, the middle and a seeded
/// pseudo-random fill.
func sampleCells(count: Int, width w: Int, height h: Int, seed: UInt64) -> [(Int, Int)] {
    var out = [(Int, Int)]()
    var seen = Set<Int>()
    func add(_ x: Int, _ y: Int) {
        let k = y * w + x
        if seen.insert(k).inserted { out.append((x, y)) }
    }
    let corners = [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1), (w / 2, h / 2),
                   (w / 4, h / 4), (3 * w / 4, h / 4), (w / 4, 3 * h / 4), (3 * w / 4, 3 * h / 4),
                   (w / 2, 1), (w / 2, h - 2), (1, h / 2), (w - 2, h / 2)]
    for (x, y) in corners { add(Swift.min(Swift.max(x, 0), w - 1), Swift.min(Swift.max(y, 0), h - 1)) }
    var s = seed &* 6364136223846793005 &+ 1442695040888963407
    while out.count < Swift.min(count, w * h) {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        let x = Int((s >> 33) % UInt64(w)), y = Int((s >> 13) % UInt64(h))
        add(x, y)
    }
    return out
}

func round3(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }

func srgb(_ c: Double) -> Double {
    let v = Swift.min(Swift.max(c, 0), 1)
    return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
}

// MARK: Build the fixture

let pictureNames = ["vivid", "pale", "bw", "warm", "coolHalf", "oneColor",
                    "teal", "split", "gold", "night", "white", "black", "grey", "sweep"]
var pictures = [String: ArtworkLightMap.Pixels]()
for name in pictureNames { pictures[name] = makePicture(name) }
// A coloured poster for the pale picture.
pictures["poster"] = makePicture("teal")

let cases: [(picture: String, poster: String?, page: String)] = [
    ("vivid", nil, "tv"), ("vivid", nil, "phone"), ("vivid", nil, "tvMusic"),
    ("vivid", nil, "mood"), ("pale", nil, "tv"), ("pale", "poster", "tv"),
    ("pale", nil, "phoneMusic"), ("bw", nil, "tv"), ("bw", nil, "phone"),
    ("warm", nil, "tv"), ("warm", nil, "film"), ("warm", nil, "dj"),
    ("coolHalf", nil, "tv"), ("coolHalf", nil, "phone"), ("coolHalf", nil, "tvMusic"),
    ("coolHalf", nil, "dj"), ("oneColor", nil, "tv"), ("oneColor", nil, "phoneMusic"),
    ("teal", nil, "tv"), ("split", nil, "tv"), ("split", nil, "phone"),
    ("gold", nil, "tv"), ("gold", nil, "phone"), ("night", nil, "tv"),
    ("night", nil, "dj"), ("white", nil, "tv"), ("black", nil, "tv"),
    ("grey", nil, "tv"), ("grey", nil, "phone"),
    ("sweep", nil, "tv"),
]

var caseJSON = [[String: Any]]()
for (index, c) in cases.enumerated() {
    let l = look(named: c.page)
    let poster = c.poster.flatMap { pictures[$0] }
    guard let m = ArtworkLightMap.room(pixels: pictures[c.picture]!, look: l, poster: poster) else {
        fatalError("room() returned nil for \(c.picture) on \(c.page)")
    }
    var points = [[Double]]()
    for (x, y) in sampleCells(count: 180, width: m.width, height: m.height, seed: UInt64(index + 1) &* 7919) {
        let i = (y * m.width + x) * 3
        points.append([Double(x), Double(y),
                       round3(srgb(Double(m.linear[i])) * 255),
                       round3(srgb(Double(m.linear[i + 1])) * 255),
                       round3(srgb(Double(m.linear[i + 2])) * 255)])
    }
    var entry: [String: Any] = [
        "name": "\(c.picture)-\(c.page)" + (c.poster != nil ? "-poster" : ""),
        "picture": c.picture,
        "page": c.page,
        "size": [Double(l.size.width), Double(l.size.height)],
        "rect": [Double(l.rect.minX), Double(l.rect.minY), Double(l.rect.width), Double(l.rect.height)],
        "params": params(l),
        "grid": [m.width, m.height],
        "isNeutral": m.isNeutral,
        "bytesRange": [Int(m.bytes.min() ?? 0), Int(m.bytes.max() ?? 0)],
        "points": points,
    ]
    if let poster = c.poster { entry["poster"] = poster }
    caseJSON.append(entry)
}

// Rendered output: blurred, resampled and dithered.
let renderedCases: [(name: String, picture: String, page: String, width: Int, height: Int)] = [
    ("vivid-tv", "vivid", "tv", 192, 108),
    ("warm-tv", "warm", "tv", 192, 108),
    ("coolHalf-phoneMusic", "coolHalf", "phoneMusic", 88, 192),
    ("bw-mood", "bw", "mood", 96, 50),
]
var renderedJSON = [[String: Any]]()
for (index, rc) in renderedCases.enumerated() {
    let l = look(named: rc.page)
    guard let m = ArtworkLightMap.room(pixels: pictures[rc.picture]!, look: l) else { fatalError("nil map") }
    let rgba = m.rendered(width: rc.width, height: rc.height)
    var points = [[Int]]()
    for (x, y) in sampleCells(count: 240, width: rc.width, height: rc.height, seed: UInt64(index + 31) &* 104729) {
        let i = (y * rc.width + x) * 4
        points.append([x, y, Int(rgba[i]), Int(rgba[i + 1]), Int(rgba[i + 2]), Int(rgba[i + 3])])
    }
    renderedJSON.append([
        "name": rc.name, "picture": rc.picture, "page": rc.page,
        "width": rc.width, "height": rc.height,
        "grid": [m.width, m.height],
        "points": points,
    ])
}

var pictureJSON = [String: String]()
for (name, p) in pictures { pictureJSON[name] = base64(p) }

let root: [String: Any] = [
    "tolerance": 1.5,
    "pictures": pictureJSON,
    "cases": caseJSON,
    "rendered": renderedJSON,
]

let outURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("fixtures/light-room.json")
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
let data = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
try data.write(to: outURL)
print("wrote \(outURL.path): \(caseJSON.count) cases, \(renderedJSON.count) rendered")
