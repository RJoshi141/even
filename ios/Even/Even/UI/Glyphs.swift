import SwiftUI

// Icons that say it without words: a ramp that climbs or drops, stairs, an elevator, a blue zone.
// Drawn in the current foreground style, decorative to VoiceOver (the text beside them carries the meaning).

/// A wedge of ground with an arrow along it: up and to the right for a climb, down for a drop.
struct SlopeGlyph: View {
    enum Way { case up, down }
    let way: Way
    var size: CGFloat = 18

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width, h = sz.height
            var wedge = Path()
            if way == .up {
                wedge.move(to: .init(x: 0, y: h)); wedge.addLine(to: .init(x: w, y: h)); wedge.addLine(to: .init(x: w, y: h * 0.42))
            } else {
                wedge.move(to: .init(x: 0, y: h * 0.42)); wedge.addLine(to: .init(x: 0, y: h)); wedge.addLine(to: .init(x: w, y: h))
            }
            wedge.closeSubpath()
            ctx.fill(wedge, with: .foreground)
            // the arrow rides above the slope, pointing the way you travel
            var arrow = Path()
            let a = way == .up ? CGPoint(x: w * 0.08, y: h * 0.62) : CGPoint(x: w * 0.08, y: h * 0.06)
            let b = way == .up ? CGPoint(x: w * 0.78, y: h * 0.06) : CGPoint(x: w * 0.78, y: h * 0.62)
            arrow.move(to: a); arrow.addLine(to: b)
            let ang = atan2(b.y - a.y, b.x - a.x), head = w * 0.3
            for d in [2.6, -2.6] {
                arrow.move(to: b)
                arrow.addLine(to: .init(x: b.x + head * cos(ang + d), y: b.y + head * sin(ang + d)))
            }
            ctx.stroke(arrow, with: .foreground, style: StrokeStyle(lineWidth: max(1.6, w * 0.11), lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Stairs, as a staircase outline.
struct StairsGlyph: View {
    var size: CGFloat = 18

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width, h = sz.height, n = 3.0
            var p = Path()
            p.move(to: .init(x: 0, y: h))
            for i in 0..<3 {
                let x = w * Double(i) / n, y = h - h * Double(i + 1) / n
                p.addLine(to: .init(x: x, y: y)); p.addLine(to: .init(x: x + w / n, y: y))
            }
            p.addLine(to: .init(x: w, y: h)); p.closeSubpath()
            ctx.fill(p, with: .foreground)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// An elevator: a car with up and down arrows.
struct ElevatorGlyph: View {
    var size: CGFloat = 18

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width, h = sz.height
            ctx.stroke(Path(roundedRect: CGRect(x: 1, y: 1, width: w - 2, height: h - 2), cornerRadius: 2),
                       with: .foreground, lineWidth: max(1.5, w * 0.09))
            var up = Path(), down = Path()
            up.move(to: .init(x: w * 0.5, y: h * 0.18)); up.addLine(to: .init(x: w * 0.75, y: h * 0.44)); up.addLine(to: .init(x: w * 0.25, y: h * 0.44))
            down.move(to: .init(x: w * 0.5, y: h * 0.82)); down.addLine(to: .init(x: w * 0.75, y: h * 0.56)); down.addLine(to: .init(x: w * 0.25, y: h * 0.56))
            ctx.fill(up, with: .foreground); ctx.fill(down, with: .foreground)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A blue zone on the map: the blue sign with the wheelchair, in the map's ink frame.
struct ParkingMark: View {
    var lit = false
    var size: CGFloat = 18

    var body: some View {
        let s = lit ? size * 1.4 : size
        Image(systemName: "figure.roll")
            .font(.system(size: s * 0.6, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: s, height: s)
            .background(Color.brand)
            .overlay(Rectangle().stroke(lit ? Color.white : Color.risoInk, lineWidth: lit ? 2.5 : 1.5))
            .background(Rectangle().fill(Color.risoInk).offset(x: lit ? 3 : 2, y: lit ? 3 : 2))
            .animation(.snappy(duration: 0.2), value: lit)
            .accessibilityHidden(true)
    }
}

/// An elevator struck through: out of service. Amber when there's another way in, red when the station is closed to you.
struct ElevatorOutGlyph: View {
    var size: CGFloat = 26
    var closed = false

    var body: some View {
        ElevatorGlyph(size: size)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "xmark").font(.system(size: size * 0.3, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: size * 0.5, height: size * 0.5)
                    .background(closed ? Color.ink : Color.signRed, in: Circle())
                    .overlay(Circle().stroke(Color.ink, lineWidth: 1.5))
                    .offset(x: size * 0.2, y: size * 0.2)
            }
            .accessibilityHidden(true)
    }
}

/// The loud version, for anywhere an elevator is out: a solid block that can't be read past.
/// `.out`: amber, the station is open but use another entrance. `.closed`: red, you can't get on or off here.
struct ElevatorBanner: View {
    enum Level { case out, closed }
    let level: Level
    let title: String            // "Elevator out"
    var lines: [String] = []     // which ones: "Powell · Hallidie Plaza - Street Elevator"
    var note: String? = nil      // what to do: "Use another entrance"
    var compact = false

    private var fill: Color { level == .closed ? .signRed : .sun }
    private var text: Color { level == .closed ? .white : .ink }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ElevatorOutGlyph(size: compact ? 20 : 26, closed: level == .closed)
                .foregroundStyle(text)
                .padding(.top, 2).padding(.trailing, 4)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.evenFixed(compact ? 12 : 13, .heavy)).tracking(1).textCase(.uppercase)
                ForEach(lines, id: \.self) { Text($0).font(.even(compact ? .caption : .footnote, .bold)) }
                if let note { Text(note).font(.even(.caption, .semibold)).opacity(0.85) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(text)
        .padding(compact ? 9 : 12)
        .brutal(fill: fill, shadow: 3)
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([title] + lines + [note].compactMap { $0 }).joined(separator: ". "))
    }
}

/// On a stop's map mark: a small elevator badge, so outages show before you tap.
struct ElevatorBadge: View {
    var closed = false
    var body: some View {
        ElevatorGlyph(size: 9)
            .foregroundStyle(closed ? Color.white : Color.ink)
            .padding(1.5)
            .background(closed ? Color.signRed : Color.sun)
            .overlay(Rectangle().stroke(Color.ink, lineWidth: 1.2))
            .accessibilityHidden(true)
    }
}
