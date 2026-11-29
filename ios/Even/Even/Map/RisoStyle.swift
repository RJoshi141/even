import Foundation
import UIKit

// The basemap printed like a two-ink risograph. The style files are generated from the web app's own
// style (web/scripts/ios-map-style.ts), so the phone and the web draw the same map:
// riso-ground.json is orange with paper streets, riso-paper.json (inside the ring) swaps them.

enum Riso {
    // a touch more yellow than the web's #FF6A13: on the phone the same hex reads redder
    static let orange = UIColor(red: 1, green: 117 / 255, blue: 24 / 255, alpha: 1)        // #FF7518
    static let paper = UIColor(red: 252 / 255, green: 251 / 255, blue: 248 / 255, alpha: 1)  // #FCFBF8
    static let ink = UIColor(red: 21 / 255, green: 18 / 255, blue: 15 / 255, alpha: 1)       // #15120F

    enum Plate: String { case ground, paper }

    /// The GeoJSON sources our own data goes into, declared empty in the style files.
    static let dataSources = ["network", "reach-blocked", "reach", "gap", "route", "stops", "inspect"]

    static func styleURL(_ plate: Plate) -> URL? {
        Bundle.main.url(forResource: "riso-\(plate.rawValue)", withExtension: "json")
    }

    // MARK: print textures, drawn once

    static let imageNames = ["riso-dots", "riso-rules", "riso-dots-paper", "riso-rules-paper", "stop-square"]

    static func image(named name: String) -> UIImage? {
        func tile(_ size: CGFloat, _ draw: @escaping (CGContext) -> Void) -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)
                .image { draw($0.cgContext) }
        }
        func dots(_ bg: UIColor, _ fg: UIColor, _ r: CGFloat) -> UIImage {
            tile(6) { c in
                c.setFillColor(bg.cgColor)
                c.fill(CGRect(x: 0, y: 0, width: 6, height: 6))
                c.setFillColor(fg.cgColor)
                let centers: [CGPoint] = [.init(x: 0, y: 0), .init(x: 6, y: 0), .init(x: 0, y: 6), .init(x: 6, y: 6), .init(x: 3, y: 3)]
                for p in centers { c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)) }
            }
        }
        func rules(_ bg: UIColor, _ fg: UIColor, _ h: CGFloat) -> UIImage {
            tile(4) { c in
                c.setFillColor(bg.cgColor)
                c.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
                c.setFillColor(fg.cgColor)
                c.fill(CGRect(x: 0, y: 0, width: 4, height: h))
            }
        }
        switch name {
        case "riso-dots": return dots(orange, paper, 1.15)
        case "riso-rules": return rules(orange, paper, 1.6)
        case "riso-dots-paper": return dots(paper, orange, 1.05)
        case "riso-rules-paper": return rules(paper, orange, 1.1)
        case "stop-square":
            return tile(12) { c in
                c.setFillColor(ink.cgColor)
                c.fill(CGRect(x: 1, y: 1, width: 10, height: 10))
            }
        default: return nil
        }
    }
}
