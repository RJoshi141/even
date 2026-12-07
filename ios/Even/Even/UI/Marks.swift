import SwiftUI

// Small shared pieces: A and B, the wordmark, curb markers, and the animated mobility icons.

extension Color {
    /// the map's ground, and the ink and paper drawn over it; they follow the map style in use
    static var riso: Color { Color(Riso.band) }
    static var risoPaper: Color { Color(Riso.paper) }
    static var risoInk: Color { Color(Riso.ink) }
    static let darkPanel = Color(red: 21 / 255, green: 18 / 255, blue: 15 / 255)
    static let darkRaised = Color(red: 35 / 255, green: 32 / 255, blue: 28 / 255)
    static let darkLine = Color.white.opacity(0.14)
    static let darkMute = Color(red: 170 / 255, green: 165 / 255, blue: 156 / 255)
    static let blueLit = Color(red: 124 / 255, green: 157 / 255, blue: 1)      // the brand blue, readable on black
    static let signRed = Color(red: 217 / 255, green: 52 / 255, blue: 43 / 255)
}

/// A or B. B is the blue one, like on the map.
struct LetterPin: View {
    let letter: String
    var size: CGFloat = 30
    var filled: Bool? = nil
    var big = false

    var body: some View {
        let blue = filled ?? (letter == "B")
        Text(letter)
            .font(.evenFixed(size * 0.48, .bold))
            .foregroundStyle(blue ? Color.white : Color.ink)
            .frame(width: size, height: size)
            .background(blue ? Color.brand : Color.white, in: Circle())
            .overlay(Circle().stroke(Color.ink, lineWidth: big ? 2.5 : 1.5))
            .background(Circle().fill(Color.ink).offset(x: big ? 3 : 0, y: big ? 3 : 0))
            .accessibilityHidden(true)
    }
}

struct Wordmark: View {
    var size: CGFloat = 24
    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: size * 0.06) {
            Text("even").font(.evenFixed(size, .bold)).tracking(-size * 0.04)
            Rectangle().fill(Color.brand).frame(width: size * 0.24, height: size * 0.24).padding(.bottom, size * 0.14)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Even")
    }
}

struct CurbMarker: View {
    enum Kind { case unknown, poorRamp, barrier, ramp }
    let kind: Kind

    var body: some View {
        Group {
            if kind == .ramp {
                Image(systemName: "checkmark").font(.system(size: 9, weight: .black))
            } else {
                Text(kind == .unknown ? "?" : kind == .poorRamp ? "!" : "×").font(.evenFixed(11, .bold))
            }
        }
        .foregroundStyle(kind == .poorRamp ? Color.ink : Color.white)
        .frame(width: 18, height: 18)
        .background(kind == .unknown ? Color(hex: 0x6B7280) : kind == .poorRamp ? Color.sun : kind == .ramp ? Color.brand : Color.risoInk)
        .overlay(Rectangle().stroke(Color.ink, lineWidth: 1.5))
        .accessibilityHidden(true)
    }
}

/// How someone gets around, moving the way they move: wheels turn and arms push, a power chair hums
/// along, a walker steps with the cane, a stroller rolls and bounces. The same glyphs and motions as
/// the web (web/src/components/icons.tsx and .pi in styles.css). Plays twice when picked, and on tap.
struct MovingPresetIcon: View {
    let preset: Preset
    var size: CGFloat = 22
    var active = false
    /// replay the motion when the icon itself is tapped. Off by default: inside a Button the tap
    /// would go to the icon and the button's own action would never run.
    var replayOnTap = false
    @State private var start: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: start == nil)) { tl in
            let t = start.map { tl.date.timeIntervalSince($0) } ?? 0
            PresetGlyph(preset: preset, size: size, t: t < PresetGlyph.duration(preset) ? t : 0)
                .onChange(of: t >= PresetGlyph.duration(preset)) { _, done in if done { start = nil } }
        }
        .onChange(of: active) { _, on in if on { play() } }
        .onChange(of: preset) { if active { play() } }
        .onAppear { if active { play() } }
        .simultaneousGesture(TapGesture().onEnded { play() }, including: replayOnTap ? .all : .none)
        .allowsHitTesting(replayOnTap)
        .accessibilityHidden(true)
    }

    private func play() { if !reduceMotion { start = .now } }
}

/// The glyph drawn on a 24-point grid, posed at time `t` seconds into its motion (0 is at rest).
struct PresetGlyph: View {
    let preset: Preset
    var size: CGFloat = 22
    var t: Double = 0

    /// two loops of the main motion, like the web
    static func duration(_ p: Preset) -> Double {
        switch p {
        case .manualWheelchair, .powerWheelchair: 2.2
        case .walker: 1.8
        case .stroller: 1.6
        }
    }

    var body: some View {
        Canvas { ctx, sz in
            let k = sz.width / 24
            ctx.scaleBy(x: k, y: k)
            let style = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            func stroke(_ p: Path, _ c: GraphicsContext? = nil, width: CGFloat = 2, dash: [CGFloat] = []) {
                var st = style; st.lineWidth = width; st.dash = dash
                (c ?? ctx).stroke(p, with: .foreground, style: st)
            }
            func line(_ pts: [CGPoint]) -> Path { var p = Path(); p.addLines(pts); return p }
            func circle(_ c: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
            func turned(_ origin: CGPoint, _ deg: Double) -> GraphicsContext {
                var c = ctx
                c.translateBy(x: origin.x, y: origin.y); c.rotate(by: .degrees(deg)); c.translateBy(x: -origin.x, y: -origin.y)
                return c
            }
            func moved(_ dx: Double, _ dy: Double) -> GraphicsContext { var c = ctx; c.translateBy(x: dx, y: dy); return c }
            /// the open wheel: an arc around the hub, from `a` round (the long way, anticlockwise) to `b`
            func wheel(_ hub: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Path {
                let r = hypot(a.x - hub.x, a.y - hub.y)
                var p = Path()
                p.addArc(center: hub, radius: r, startAngle: .radians(atan2(a.y - hub.y, a.x - hub.x)),
                         endAngle: .radians(atan2(b.y - hub.y, b.x - hub.x)), clockwise: true)
                return p
            }
            func spokes(_ hub: CGPoint) -> Path {
                var p = Path()
                for deg in [-90.0, 30, 150] {
                    p.move(to: hub)
                    p.addLine(to: CGPoint(x: hub.x + 2.39 * cos(deg * .pi / 180), y: hub.y + 2.39 * sin(deg * .pi / 180)))
                }
                return p
            }
            let on = t > 0

            switch preset {
            case .manualWheelchair, .powerWheelchair:
                let power = preset == .powerWheelchair
                let x: CGFloat = power ? 2 : 0
                let hub = CGPoint(x: 10.58 + x, y: 15.69)
                let spin = on ? Motion.spin(t, power ? 0.55 : 1.1) : 0
                stroke(circle(CGPoint(x: 13 + x, y: 4), 2), moved(0, on ? Motion.bob(t) : 0))
                stroke(line([.init(x: 12 + x, y: 7.5), .init(x: 12 + x, y: 13), .init(x: 17 + x, y: 13), .init(x: 19.5 + x, y: 18.5)]))
                stroke(line([.init(x: 12 + x, y: 10), .init(x: 16 + x, y: 10)]),
                       power || !on ? nil : turned(CGPoint(x: 12, y: 10), Motion.push(t)))
                stroke(wheel(hub, CGPoint(x: 8.5 + x, y: 10.6), CGPoint(x: 15.7 + x, y: 17.7)))
                stroke(spokes(hub), turned(hub, spin), width: 1.4)
                if power {
                    let (dx, alpha) = on ? Motion.speed(t) : (0, 1)
                    var c = moved(dx, 0); c.opacity = alpha
                    stroke(line([.init(x: 1.5, y: 9), .init(x: 4.5, y: 9)]), c)
                    stroke(line([.init(x: 1, y: 12.5), .init(x: 3.5, y: 12.5)]), c)
                    stroke(line([.init(x: 1.5, y: 16), .init(x: 3.5, y: 16)]), c)
                }
            case .walker:
                let hip = CGPoint(x: 9, y: 13.5)
                stroke(circle(CGPoint(x: 10, y: 4), 2), moved(0, on ? Motion.bob(t) : 0))
                stroke(line([.init(x: 10, y: 7.5), hip]))
                stroke(line([hip, .init(x: 6.5, y: 20.5)]), turned(hip, on ? Motion.swing(t, 0.9, 15, -15) : 0))
                stroke(line([hip, .init(x: 12, y: 20.5)]), turned(hip, on ? Motion.swing(t, 0.9, -14, 13) : 0))
                stroke(line([.init(x: 9.8, y: 9.5), .init(x: 14.5, y: 12), .init(x: 16, y: 21)]),
                       turned(CGPoint(x: 9.8, y: 9.5), on ? Motion.swing(t, 0.9, -5, 6) : 0))
            case .stroller:
                let (dy, deg) = on ? Motion.roll(t) : (0, 0)
                var body = turned(CGPoint(x: 12, y: 15), deg); body.translateBy(x: 0, y: dy)
                var hood = Path()
                hood.move(to: .init(x: 12, y: 3.5))
                hood.addArc(center: .init(x: 12, y: 10.5), radius: 7, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
                hood.addLine(to: .init(x: 12, y: 10.5)); hood.closeSubpath()
                var basket = Path()
                basket.move(to: .init(x: 5, y: 10.5)); basket.addLine(to: .init(x: 19, y: 10.5))
                basket.addArc(center: .init(x: 14, y: 10.5), radius: 5, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
                basket.addLine(to: .init(x: 10, y: 15.5))
                basket.addArc(center: .init(x: 10, y: 10.5), radius: 5, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
                basket.closeSubpath()
                stroke(hood, body); stroke(basket, body)
                stroke(line([.init(x: 5, y: 10.5), .init(x: 3.4, y: 6), .init(x: 1.5, y: 6)]), body)
                let spin = on ? Motion.spin(t, 0.8) : 0
                for wx in [8.0, 16.0] {
                    let c = CGPoint(x: wx, y: 19)
                    stroke(circle(c, 1.7), turned(c, spin), dash: [2.4, 1])
                }
            }
        }
        .frame(width: size, height: size)
    }
}

/// The web's keyframes (styles.css, pi-*), as functions of time.
private enum Motion {
    static func phase(_ t: Double, _ period: Double) -> Double { (t / period).truncatingRemainder(dividingBy: 1) }
    static func ease(_ x: Double) -> Double { x * x * (3 - 2 * x) }

    /// keyframes [(at, value)], eased between each pair
    static func keys(_ p: Double, _ k: [(Double, Double)]) -> Double {
        for i in 1..<k.count where p <= k[i].0 {
            let (a, b) = (k[i - 1], k[i])
            return a.1 + (b.1 - a.1) * ease((p - a.0) / (b.0 - a.0))
        }
        return k.last!.1
    }

    static func spin(_ t: Double, _ period: Double) -> Double { phase(t, period) * 360 }
    static func push(_ t: Double) -> Double { keys(phase(t, 1.1), [(0, 0), (0.45, 28), (1, 0)]) }
    static func bob(_ t: Double, _ period: Double = 0.55) -> Double { keys(phase(t, period), [(0, 0), (0.5, -0.7), (1, 0)]) }
    static func swing(_ t: Double, _ period: Double, _ a: Double, _ b: Double) -> Double {
        keys(phase(t, period), [(0, 0), (0.25, a), (0.75, b), (1, 0)])
    }
    static func speed(_ t: Double) -> (Double, Double) {
        let p = phase(t, 0.55)
        return (1.6 + (-1.8 - 1.6) * (1 - pow(1 - p, 2)), p < 0.35 ? p / 0.35 : 1 - (p - 0.35) / 0.65)
    }
    static func roll(_ t: Double) -> (Double, Double) {
        let p = phase(t, 0.8)
        return (keys(p, [(0, 0), (0.3, -0.9), (0.65, 0.2), (1, 0)]), keys(p, [(0, 0), (0.3, -2.5), (0.65, 1), (1, 0)]))
    }
}
