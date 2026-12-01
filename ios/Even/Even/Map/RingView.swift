import SwiftUI
import UIKit

/// What's written around the ring.
struct RingLabels: Equatable {
    var badge: String        // the big number on the rim
    var before: String?      // reads into the badge: "MAX ROLL"
    var after: String?       // reads out of it: "MIN · 0.4 MI"
    var opposite: String?    // across the ring: "● 4 STATIONS · 60% OF PATHS"
}

private func norm(_ deg: Double) -> Double { (deg.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) }

/// A point on a circle, angle in degrees clockwise from the top.
func polar(_ c: CGPoint, _ r: CGFloat, _ deg: Double) -> CGPoint {
    let a = deg * .pi / 180
    return CGPoint(x: c.x + r * sin(a), y: c.y - r * cos(a))
}

/// The rim of the paper ring: an ink circle and words set along the curve, with bands in the map's ground colour behind
/// them so map lines don't run through the letters. The badge is a separate view so it can be dragged.
struct RingRim: View {
    let center: CGPoint
    let radius: CGFloat
    let angle: Double          // where the badge sits, degrees clockwise from the top
    let labels: RingLabels
    let badgeSize: CGFloat

    var body: some View {
        Canvas { ctx, _ in
            let size = max(12, min(19, 10 + radius / 30))
            let textR = radius + 8 + size * 0.55
            let gap = Double(badgeSize + 10) / Double(textR) * 180 / .pi
            let side: Double = norm(angle) > 90 && norm(angle) < 270 ? -1 : 1
            var items: [(String, Double, CGFloat)] = []
            if let b = labels.before, radius > 110 { items.append((b, -1, size)) }
            if let a = labels.after { items.append((a, 1, size)) }

            for (text, dir, sz) in items {
                let span = width(text, sz) / Double(textR) * 180 / .pi
                let mid = angle + dir * side * (gap + span / 2)
                draw(text, mid: mid, size: sz, radius: textR, in: ctx)
            }
            if let o = labels.opposite, radius > 80 {
                draw(o, mid: angle + 180, size: size * 0.78, radius: radius + 8 + size * 0.45, in: ctx)
            }
            ctx.stroke(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                       with: .color(Color(Riso.ink)), lineWidth: 3.5)
        }
        .allowsHitTesting(false)
    }

    private func font(_ size: CGFloat) -> UIFont { .systemFont(ofSize: size, weight: .heavy) }
    private func tracking(_ size: CGFloat) -> CGFloat { size * 0.06 }

    private func charWidth(_ ch: Character, _ size: CGFloat) -> CGFloat {
        (String(ch) as NSString).size(withAttributes: [.font: font(size)]).width + tracking(size)
    }

    private func width(_ s: String, _ size: CGFloat) -> CGFloat { s.reduce(0) { $0 + charWidth($1, size) } }

    /// Text centered on `mid` around the ring. On the bottom half it runs the other way so it reads upright.
    private func draw(_ text: String, mid: Double, size: CGFloat, radius r: CGFloat, in ctx: GraphicsContext) {
        let total = width(text, size)
        let spanRad = Double(total / r)
        let flip = norm(mid) > 90 && norm(mid) < 270
        let midRad = mid * .pi / 180

        // the clear band behind the words
        var band = Path()
        let steps = 24
        for i in 0...steps {
            let t = midRad - spanRad / 2 - 0.04 + (spanRad + 0.08) * Double(i) / Double(steps)
            let p = CGPoint(x: center.x + r * sin(t), y: center.y - r * cos(t))
            if i == 0 { band.move(to: p) } else { band.addLine(to: p) }
        }
        ctx.stroke(band, with: .color(Color(Riso.band)), style: StrokeStyle(lineWidth: size * 1.55, lineCap: .round))

        var offset: CGFloat = 0
        for ch in text {
            let w = charWidth(ch, size)
            let along = Double((offset + w / 2) / r)
            let theta = flip ? midRad + spanRad / 2 - along : midRad - spanRad / 2 + along
            let pos = CGPoint(x: center.x + r * sin(theta), y: center.y - r * cos(theta))
            var layer = ctx
            layer.translateBy(x: pos.x, y: pos.y)
            layer.rotate(by: .radians(flip ? theta + .pi : theta))
            layer.draw(Text(String(ch)).font(.system(size: size, weight: .heavy)).foregroundColor(Color(Riso.ink)),
                       at: .zero, anchor: .center)
            offset += w
        }
    }
}

/// The number on the rim. On Reach it's a dial: turn it around the ring, pull it out to give more time.
struct RingBadge: View {
    let text: String
    let size: CGFloat
    let live: Bool
    /// fixed colours, for pictures that don't follow the map style (the intro)
    var ink: Color? = nil
    var paper: Color? = nil

    var body: some View {
        ZStack {
            Circle().fill(ink ?? Color(Riso.ink)).frame(width: (size + 7) * 2, height: (size + 7) * 2)
            Circle().fill(paper ?? Color(Riso.paper)).frame(width: (size + 3.5) * 2, height: (size + 3.5) * 2)
            Circle().fill(ink ?? Color(Riso.ink)).frame(width: size * 2, height: size * 2)
            Text(text)
                .font(.system(size: size * 0.95, weight: .heavy).width(.expanded))
                .foregroundStyle(paper ?? Color(Riso.paper))
                .contentTransition(.numericText())
                .monospacedDigit()
        }
        .contentShape(Circle())
        .accessibilityElement(children: .ignore)
    }
}
