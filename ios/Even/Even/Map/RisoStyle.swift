import Foundation
import UIKit

// The basemap, drawn like prettymaps: every building its own colour from a small palette, streets in
// one ink, greens and dotted water. The style files are generated from the web app's own styles
// (web/scripts/ios-map-style.ts), one pair per map style: the city everywhere ("ground", washed out)
// and the full-colour plate inside the ring ("paper", drawn a zoom closer at twice the size).

/// A map style. The same four as the web; the palettes are prettymapp's own, plus a dark one.
enum MapLook: String, CaseIterable, Identifiable {
    case peach, auburn, citrus, midnight
    var id: String { rawValue }

    var name: String {
        switch self {
        case .peach: "Peach"
        case .auburn: "Auburn"
        case .citrus: "Citrus"
        case .midnight: "Midnight"
        }
    }

    struct Palette {
        let bg: UInt32
        let buildings: [UInt32]
        let edge: UInt32
        let street: UInt32
        let water: UInt32
        let waterDots: UInt32?
        let grass: UInt32
        let grassDots: UInt32?
        let dark: Bool
    }

    // the same values as PALETTES in web/src/lib/pretty.ts
    var palette: Palette {
        switch self {
        case .peach: Palette(bg: 0xF2F4CB, buildings: [0xFFC857, 0xE9724C, 0xC5283D], edge: 0x2F3737, street: 0x2F3737,
                             water: 0xA1E3FF, waterDots: 0x2F3737, grass: 0xD0F1BF, grassDots: nil, dark: false)
        case .auburn: Palette(bg: 0xF2F4CB, buildings: [0x433633, 0xFF5E5B, 0xFF5E5B], edge: 0x2F3737, street: 0x2F3737,
                              water: 0xA8E1E6, waterDots: 0x9BC3D4, grass: 0x8BB174, grassDots: 0xA7C497, dark: false)
        case .citrus: Palette(bg: 0xEAE2B7, buildings: [0xFFFF3F, 0xF4D58D, 0xF5CB5C], edge: 0x2F3737, street: 0xFFFFFF,
                              water: 0x007F5F, waterDots: nil, grass: 0x55A630, grassDots: 0x80B918, dark: false)
        case .midnight: Palette(bg: 0x0D0E12, buildings: [0x5470A8, 0xB8975A, 0x8274B0, 0x4C8F88, 0xA8616E], edge: 0x0D0E12,
                                street: 0x2B2F3A, water: 0x0F2A3D, waterDots: 0x2C6A94, grass: 0x14322A, grassDots: nil, dark: true)
        }
    }

    var bg: UIColor { UIColor(hex: palette.bg) }
    var dark: Bool { palette.dark }
}

enum Riso {
    /// The style in use, so every piece drawn over the map (the ring, pins, markers) can match it.
    static var look: MapLook = MapLook(rawValue: UserDefaults.standard.string(forKey: "look") ?? "") ?? .peach

    static let paperWhite = UIColor(red: 252 / 255, green: 251 / 255, blue: 248 / 255, alpha: 1)  // #FCFBF8
    static let inkBlack = UIColor(red: 21 / 255, green: 18 / 255, blue: 15 / 255, alpha: 1)        // #15120F
    static let inkLight = UIColor(hex: 0xE8EAF0)

    /// ink and paper over the map: on the dark style they swap, so the ring and its badge stay readable
    static var ink: UIColor { look.dark ? inkLight : inkBlack }
    static var paper: UIColor { look.dark ? look.bg : paperWhite }
    /// the clear band behind the ring's words
    static var band: UIColor { look.bg }

    enum Plate: String { case ground, paper }

    /// The GeoJSON sources our own data goes into, declared empty in the style files.
    static let dataSources = ["network", "reach-blocked", "reach", "gap", "route", "ride", "ride-stops", "stops", "inspect"]

    static func styleURL(_ look: MapLook, _ plate: Plate) -> URL? {
        Bundle.main.url(forResource: "map-\(look.rawValue)-\(plate.rawValue)", withExtension: "json")
    }

    // MARK: textures, drawn when a style asks for them

    static var imageNames: [String] {
        var names = ["stop-square"]
        for l in MapLook.allCases {
            if l.palette.waterDots != nil { names += ["pretty-water-\(l.rawValue)", "pretty-water-\(l.rawValue)-faint"] }
            if l.palette.grassDots != nil { names += ["pretty-grass-\(l.rawValue)", "pretty-grass-\(l.rawValue)-faint"] }
        }
        return names
    }

    /// Mixes a colour toward another, like the web's mix(): t = 0 keeps it, 1 is all `to`.
    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UIColor {
        func ch(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xFF) }
        func m(_ s: UInt32) -> CGFloat { CGFloat((ch(a, s) + (ch(b, s) - ch(a, s)) * t) / 255) }
        return UIColor(red: m(16), green: m(8), blue: m(0), alpha: 1)
    }

    static func image(named name: String) -> UIImage? {
        func tile(_ size: CGFloat, _ draw: @escaping (CGContext) -> Void) -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)
                .image { draw($0.cgContext) }
        }
        func dots(_ bg: UIColor, _ fg: UIColor) -> UIImage {
            tile(7) { c in
                c.setFillColor(bg.cgColor)
                c.fill(CGRect(x: 0, y: 0, width: 7, height: 7))
                c.setFillColor(fg.cgColor)
                let centers: [CGPoint] = [.init(x: 0, y: 0), .init(x: 7, y: 0), .init(x: 0, y: 7), .init(x: 7, y: 7), .init(x: 3.5, y: 3.5)]
                for p in centers { c.fillEllipse(in: CGRect(x: p.x - 1.1, y: p.y - 1.1, width: 2.2, height: 2.2)) }
            }
        }
        if name == "stop-square" {
            return tile(12) { c in
                c.setFillColor(inkBlack.cgColor)
                c.fill(CGRect(x: 1, y: 1, width: 10, height: 10))
            }
        }
        // pretty-water-peach, pretty-grass-auburn-faint, ...
        let parts = name.split(separator: "-").map(String.init)
        guard parts.count >= 3, parts[0] == "pretty", let look = MapLook(rawValue: parts[2]) else { return nil }
        let p = look.palette, faint = parts.count == 4
        let (fill, dot): (UInt32, UInt32?) = parts[1] == "water" ? (p.water, p.waterDots) : (p.grass, p.grassDots)
        guard var d = dot else { return nil }
        // water dots in the edge ink are softened toward the water, like the web
        if parts[1] == "water" && d == p.edge { d = rgb(mix(p.edge, p.water, 0.35)) }
        return faint ? dots(mix(fill, p.bg, 0.62), mix(d, p.bg, 0.62)) : dots(UIColor(hex: fill), UIColor(hex: d))
    }

    private static func rgb(_ c: UIColor) -> UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return UInt32(r * 255) << 16 | UInt32(g * 255) << 8 | UInt32(b * 255)
    }
}
