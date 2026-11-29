import CoreLocation
import SwiftUI

/// Five short pages, the same as the web: what Even is, what it checks, how you get around,
/// the two ways to plan, and where to start.
struct Onboarding: View {
    var onFinish: () -> Void

    private static let steps = ["Welcome", "What it checks", "You", "Two ways", "Start"]

    @AppStorage("preset") private var presetRaw = Preset.manualWheelchair.rawValue
    @AppStorage("mode") private var modeRaw = Plan.Mode.route.rawValue
    @State private var page = 0
    @State private var asking = false
    @State private var note: String?

    private var choice: Preset { Preset(rawValue: presetRaw) ?? .manualWheelchair }

    var body: some View {
        VStack(spacing: 0) {
            bar
            TabView(selection: $page) {
                welcome.tag(0)
                checks.tag(1)
                you.tag(2)
                modes.tag(3)
                start.tag(4)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.snappy, value: page)
            actions
        }
        .background(GridPaper())
        .preferredColorScheme(.light)
    }

    // MARK: chrome

    private var bar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Wordmark(size: 26)
                Spacer()
                Button("Skip to the map") { onFinish() }.font(.even(.subheadline, .semibold)).tint(.ink)
            }
            HStack(spacing: 4) {
                ForEach(Self.steps.indices, id: \.self) { i in
                    Capsule().fill(i <= page ? Color.brand : Color.hairline).frame(height: 4)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(page + 1) of \(Self.steps.count), \(Self.steps[page])")
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if page > 0 {
                Button { page -= 1 } label: {
                    Image(systemName: "arrow.left").font(.system(size: 17, weight: .heavy)).frame(width: 54, height: 54)
                }
                .buttonStyle(BrutalButtonStyle())
                .accessibilityLabel("Back")
            }
            if page < 4 {
                primary(page == 0 ? "Get started" : "Continue", "arrow.right") { page += 1 }
            } else if note != nil {
                primary("Open the map", "arrow.right") { onFinish() }
            } else {
                primary(asking ? "Asking…" : "Use my location", "location.fill") { Task { await useLocation() } }
                    .disabled(asking)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .tint(.ink)
    }

    private func primary(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack { Text(title).shout(.headline); Image(systemName: icon).font(.system(size: 16, weight: .heavy)) }
                .foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 54)
        }
        .buttonStyle(BrutalButtonStyle(fill: .brand))
    }

    // MARK: pages

    private func headline(_ outline: [String], _ blue: String) -> some View {
        VStack(alignment: .leading, spacing: -4) {
            ForEach(outline, id: \.self) { OutlineText(text: $0, font: .evenFixed(40, .bold), tracking: -1, fill: .paper) }
            Text(blue).font(.evenFixed(40, .bold)).tracking(-1).foregroundStyle(Color.brand)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func lede(_ t: String) -> some View {
        Text(t).font(.even(.body)).foregroundStyle(Color.inkSoft).fixedSize(horizontal: false, vertical: true)
    }

    private func pageScroll<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 20) { c() }.padding(20) }.scrollIndicators(.hidden)
    }

    private var welcome: some View {
        pageScroll {
            WelcomeArt().frame(maxWidth: .infinity).frame(height: 300)
            headline(["DIRECTIONS", "THAT KNOW"], "THE HILLS.")
            lede("Regular map apps send everyone the same way. In San Francisco that can mean a 15% hill, a corner with no curb ramp, or stairs in the middle of the route. Even plans step-free routes around all of that, for how you get around, and shows you why.")
            HStack(alignment: .top, spacing: 10) {
                fact("Every", "sidewalk measured for slope, both ways")
                fact("77%", "of crossings checked for curb ramps")
                fact("0", "accounts. It all runs on your phone")
            }
        }
    }

    private func fact(_ big: String, _ small: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(big).font(.evenFixed(22, .bold)).foregroundStyle(Color.brand)
            Text(small).font(.even(.caption)).foregroundStyle(Color.inkSoft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static let hillBars: [(CGFloat, Color)] = [
        (6, .slopeEasy), (10, .slopeEasy), (18, .slopeModerate), (26, .slopeModerate),
        (36, .slopeOver), (22, .slopeModerate), (8, .slopeEasy), (4, .slopeEasy),
    ]

    private var checks: some View {
        pageScroll {
            headline(["WHAT EVEN"], "CHECKS.")
            lede("Three things decide whether a block works for you. Even checks all three on every route, using open city data, and marks anything it isn't sure about.")
            check("01", "Slope", "Every sidewalk is cut into short runs and measured with USGS elevation data. Uphill and downhill are scored separately, because they're not the same effort.") {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array(Self.hillBars.enumerated()), id: \.offset) { _, b in
                        Rectangle().fill(b.1).frame(width: 11, height: b.0)
                    }
                }
                .frame(height: 40, alignment: .bottom)
            }
            check("02", "Curb ramps", "San Francisco's own curb ramp survey is matched to both ends of every crosswalk. Steep or worn ramps get a !, unsurveyed corners a ?, and missing ramps an ×.") {
                HStack(spacing: 8) { CurbMarker(kind: .poorRamp); CurbMarker(kind: .unknown); CurbMarker(kind: .barrier) }
            }
            check("03", "Steps", "Stairs and steps from OpenStreetMap are left out of every route. If nothing fits the whole way, Even gets you as close as it can and tells you how far is left.") {
                Image(systemName: "stairs").font(.system(size: 30, weight: .bold)).foregroundStyle(Color.ink)
                    .overlay(Rectangle().fill(Color.warning).frame(width: 46, height: 3).rotationEffect(.degrees(32)))
            }
        }
    }

    private func check<A: View>(_ n: String, _ title: String, _ text: String, @ViewBuilder art: () -> A) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom) {
                art()
                Spacer()
                Text(n).font(.evenFixed(13, .bold)).foregroundStyle(Color.brand)
            }
            Text(title).shout(.headline)
            Text(text).font(.even(.subheadline)).foregroundStyle(Color.inkSoft).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .brutal()
    }

    private var you: some View {
        let p = choice.profile
        return pageScroll {
            headline(["HOW DO YOU"], "GET AROUND?")
            lede("Each choice sets your limits: how steep you can go up, how steep you can go down, and whether every corner needs a ramp. You can change it anytime.")
            VStack(spacing: 10) {
                ForEach(Preset.allCases) { preset in
                    let on = preset == choice
                    Button { withAnimation(.snappy) { presetRaw = preset.rawValue } } label: {
                        HStack(spacing: 12) {
                            MovingPresetIcon(preset: preset, size: 26, active: on)
                                .foregroundStyle(on ? .white : Color.ink)
                                .frame(width: 44, height: 44)
                                .background(on ? Color.brand : Color.paperDeep, in: RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.label).shout(.subheadline)
                                Text(preset.blurb).font(.even(.caption)).foregroundStyle(Color.inkSoft)
                            }
                            Spacer()
                            Text("↑\(Int(preset.profile.maxUphill)) ↓\(Int(preset.profile.maxDownhill))")
                                .font(.evenFixed(13, .bold)).monospacedDigit()
                        }
                        .foregroundStyle(Color.ink)
                        .padding(12)
                    }
                    .buttonStyle(BrutalButtonStyle(fill: on ? .brandSoft : .paper, shadow: on ? 4 : 2))
                    .accessibilityLabel("\(preset.label). \(preset.limits)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Your limits").shout(.caption)
                Text("↑\(Int(p.maxUphill))%  ↓\(Int(p.maxDownhill))%").font(.evenFixed(30, .bold)).monospacedDigit()
                    .contentTransition(.numericText())
                Text("Even won't send you up anything steeper than \(Int(p.maxUphill))% or down anything steeper than \(Int(p.maxDownhill))%. No steps\(p.requireRamps ? ", and a ramp at every curb." : ". Curbs without ramps are fine.")")
                    .font(.even(.subheadline)).foregroundStyle(Color.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .brutal()
            .animation(.snappy, value: presetRaw)
        }
    }

    private var modes: some View {
        pageScroll {
            headline(["TWO WAYS"], "TO PLAN.")
            lede("Pick one to start with. You can switch anytime from the tabs at the top.")
            mode(.route, "Route A to B", "The gentlest way between two places, with every hill, curb and step on the way, and why Even chose it.")
            mode(.reach, "Reach from A", "Everywhere you can get to in a few minutes within your limits, and which BART and Muni stations are in reach.")
            VStack(alignment: .leading, spacing: 10) {
                tip(AnyView(LetterPin(letter: "A", size: 22)), "Drag A or B", "on the map and the route redraws as you move.")
                tip(AnyView(Image(systemName: "hand.tap.fill").font(.system(size: 18))), "Tap any sidewalk", "to see its slope, surface and curbs.")
                tip(AnyView(Text("10").font(.evenFixed(11, .bold)).foregroundStyle(Color.risoPaper)
                    .frame(width: 24, height: 24).background(Color.risoInk, in: Circle())),
                    "Turn the number on the ring", "to change the time in Reach.")
            }
        }
    }

    private func mode(_ m: Plan.Mode, _ title: String, _ text: String) -> some View {
        let on = modeRaw == m.rawValue
        return Button { withAnimation(.snappy) { modeRaw = m.rawValue } } label: {
            HStack(spacing: 14) {
                RingArt(mode: m).frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).shout(.subheadline)
                    Text(text).font(.even(.caption)).foregroundStyle(Color.inkSoft).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.ink).padding(12)
        }
        .buttonStyle(BrutalButtonStyle(fill: on ? .brandSoft : .paper, shadow: on ? 4 : 2))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func tip(_ icon: AnyView, _ bold: String, _ rest: String) -> some View {
        HStack(spacing: 12) {
            icon.frame(width: 28)
            Text("\(Text(bold).bold()) \(rest)").font(.even(.subheadline)).foregroundStyle(Color.inkSoft)
        }
    }

    private var start: some View {
        pageScroll {
            ZStack {
                StreetGrid()
                PulsingPin()
            }
            .frame(height: 220)
            .brutal()
            .rotationEffect(.degrees(1.5))
            .padding(.vertical, 6)
            headline(["START FROM"], "WHERE YOU ARE?")
            lede("Even can use your location as point A, so you only choose where you're going. It's used on your phone to plan the route and never leaves it.")
            Text("\(Text("Covered for now:").bold()) \(Coverage.description), San Francisco. Outside that, you'll start at Civic Center.")
                .font(.even(.subheadline)).foregroundStyle(Color.inkSoft)
            if let note {
                Text(note).font(.even(.subheadline)).padding(14).frame(maxWidth: .infinity, alignment: .leading).brutal()
            } else {
                Button("Start at Civic Center") { onFinish() }
                    .font(.even(.subheadline, .bold)).tint(.ink).underline()
            }
        }
    }

    private func useLocation() async {
        asking = true
        defer { asking = false }
        guard let loc = try? await LocationProvider.current() else { onFinish(); return }
        guard Coverage.contains(loc.coordinate) else {
            note = "You're outside the area Even covers so far (\(Coverage.description)), so you'll start at Civic Center. You can change it anytime."
            return
        }
        UserDefaults.standard.set(loc.coordinate.latitude, forKey: "startLat")
        UserDefaults.standard.set(loc.coordinate.longitude, forKey: "startLon")
        onFinish()
    }
}

// MARK: - art, drawn the way the map looks

/// The welcome picture: an orange plate, the paper ring, a hill the straight line runs over,
/// and the Even route drawing itself around it.
private struct WelcomeArt: View {
    @State private var drawn: CGFloat = 0
    @State private var badge = false

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            let k = s / 400
            let c = CGPoint(x: 200 * k, y: 200 * k)
            let lines: [CGFloat] = [54, 128, 200, 272, 346]
            ZStack {
                Canvas { ctx, _ in
                    ctx.fill(Path(CGRect(x: 0, y: 0, width: s, height: s)), with: .color(.riso))
                    var g = Path()
                    for v in lines { g.move(to: .init(x: v * k, y: 0)); g.addLine(to: .init(x: v * k, y: s)); g.move(to: .init(x: 0, y: v * k)); g.addLine(to: .init(x: s, y: v * k)) }
                    ctx.stroke(g, with: .color(.risoPaper), lineWidth: 5 * k)
                    // the paper plate inside the ring
                    let ring = Path(ellipseIn: CGRect(x: c.x - 138 * k, y: c.y - 138 * k, width: 276 * k, height: 276 * k))
                    ctx.drawLayer { l in
                        l.clip(to: ring)
                        l.fill(Path(CGRect(x: 0, y: 0, width: s, height: s)), with: .color(.risoPaper))
                        l.stroke(g, with: .color(.riso), lineWidth: 1.6 * k)
                        for (rx, ry) in [(56.0, 42.0), (36, 26), (16, 11)] {
                            l.stroke(Path(ellipseIn: CGRect(x: c.x - rx * k, y: c.y - ry * k, width: 2 * rx * k, height: 2 * ry * k)),
                                     with: .color(.risoInk.opacity(0.7)), lineWidth: 1.4 * k)
                        }
                        var straight = Path()
                        straight.move(to: .init(x: 128 * k, y: 272 * k)); straight.addLine(to: .init(x: 272 * k, y: 128 * k))
                        l.stroke(straight, with: .color(.risoInk), style: StrokeStyle(lineWidth: 3 * k, lineCap: .round, dash: [1, 8 * k]))
                        l.draw(Text("18% HILL").font(.system(size: 11 * k, weight: .heavy)).foregroundStyle(Color.risoInk),
                               at: .init(x: c.x, y: 149 * k))
                    }
                    ctx.stroke(ring, with: .color(.risoInk), lineWidth: 4 * k)
                }
                // the Even way: around the hill, on the flat
                let route = Path { p in
                    p.move(to: .init(x: 128 * k, y: 272 * k)); p.addLine(to: .init(x: 272 * k, y: 272 * k)); p.addLine(to: .init(x: 272 * k, y: 128 * k))
                }
                route.trim(from: 0, to: drawn).stroke(Color.risoInk, style: StrokeStyle(lineWidth: 15 * k, lineCap: .round, lineJoin: .round))
                route.trim(from: 0, to: drawn).stroke(Color.slopeEasy, style: StrokeStyle(lineWidth: 9 * k, lineCap: .round, lineJoin: .round))
                LetterPin(letter: "A", size: 30 * k * 1.3, big: true).position(x: 128 * k, y: 272 * k)
                LetterPin(letter: "B", size: 30 * k * 1.3, big: true).position(x: 272 * k, y: 128 * k)
                RingBadge(text: "12", size: 26 * k, live: false)
                    .scaleEffect(badge ? 1 : 0.2)
                    .opacity(badge ? 1 : 0)
                    .position(polar(c, 138 * k, 40))
            }
            .frame(width: s, height: s)
            .clipShape(Rectangle())
            .overlay(Rectangle().stroke(Color.ink, lineWidth: 2))
            .background(Rectangle().fill(Color.ink).offset(x: 5, y: 5))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).delay(0.3)) { drawn = 1 }
            withAnimation(.spring(duration: 0.5, bounce: 0.4).delay(1.4)) { badge = true }
        }
    }
}

/// The two modes in miniature: the paper ring around a route, or the dial ring of reach.
private struct RingArt: View {
    let mode: Plan.Mode

    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 96
            func grid(_ color: Color, _ w: CGFloat) -> (Path, Color, CGFloat) {
                var p = Path()
                for x in [16.0, 32, 48, 64, 80] { p.move(to: .init(x: x * k, y: 0)); p.addLine(to: .init(x: x * k, y: 96 * k)) }
                for y in [18.0, 36, 54, 72] { p.move(to: .init(x: 0, y: y * k)); p.addLine(to: .init(x: 96 * k, y: y * k)) }
                return (p, color, w)
            }
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.riso))
            let g = grid(.risoPaper, 2.5)
            ctx.stroke(g.0, with: .color(g.1), lineWidth: g.2 * k)
            let ring = Path(ellipseIn: CGRect(x: 16 * k, y: 16 * k, width: 64 * k, height: 64 * k))
            ctx.drawLayer { l in
                l.clip(to: ring)
                l.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.risoPaper))
                l.stroke(g.0, with: .color(.riso), lineWidth: 1.2 * k)
                if mode == .route {
                    var r = Path()
                    r.move(to: .init(x: 26 * k, y: 58 * k)); r.addLine(to: .init(x: 48 * k, y: 58 * k))
                    r.addLine(to: .init(x: 48 * k, y: 36 * k)); r.addLine(to: .init(x: 66 * k, y: 36 * k))
                    l.stroke(r, with: .color(.risoInk), style: StrokeStyle(lineWidth: 6 * k, lineCap: .round, lineJoin: .round))
                    l.stroke(r, with: .color(.slopeEasy), style: StrokeStyle(lineWidth: 3 * k, lineCap: .round, lineJoin: .round))
                } else {
                    var r = Path()
                    for x in [32.0, 48, 64] { r.move(to: .init(x: x * k, y: 22 * k)); r.addLine(to: .init(x: x * k, y: 74 * k)) }
                    for y in [32.0, 48, 64] { r.move(to: .init(x: 22 * k, y: y * k)); r.addLine(to: .init(x: 74 * k, y: y * k)) }
                    l.stroke(r, with: .color(.risoInk), lineWidth: 1.8 * k)
                }
            }
            ctx.stroke(ring, with: .color(.risoInk), lineWidth: 2.5 * k)
            func dot(_ x: CGFloat, _ y: CGFloat, _ fill: Color) {
                let p = Path(ellipseIn: CGRect(x: (x - 5) * k, y: (y - 5) * k, width: 10 * k, height: 10 * k))
                ctx.fill(p, with: .color(fill)); ctx.stroke(p, with: .color(.risoInk), lineWidth: 1.5 * k)
            }
            if mode == .route { dot(26, 58, .white); dot(66, 36, .brand) } else { dot(48, 48, .white) }
            let b = Path(ellipseIn: CGRect(x: 60 * k, y: 16 * k, width: 20 * k, height: 20 * k))
            ctx.fill(b, with: .color(.risoInk))
            ctx.draw(Text(mode == .route ? "12" : "10").font(.system(size: 9 * k, weight: .heavy)).foregroundStyle(Color.risoPaper),
                     at: .init(x: 70 * k, y: 26 * k))
        }
        .overlay(Rectangle().stroke(Color.ink, lineWidth: 2))
        .accessibilityHidden(true)
    }
}

/// A few blocks printed like the map.
private struct StreetGrid: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.riso))
            var p = Path()
            for f in [0.2, 0.4, 0.6, 0.8] { p.move(to: .init(x: size.width * f, y: 0)); p.addLine(to: .init(x: size.width * f, y: size.height)) }
            for f in [0.25, 0.5, 0.75] { p.move(to: .init(x: 0, y: size.height * f)); p.addLine(to: .init(x: size.width, y: size.height * f)) }
            ctx.stroke(p, with: .color(.risoPaper), lineWidth: 7)
        }
    }
}

private struct PulsingPin: View {
    @State private var pulse = false
    var body: some View {
        ZStack {
            Circle().stroke(Color.brand, lineWidth: 3).frame(width: 60, height: 60)
                .scaleEffect(pulse ? 2 : 0.6).opacity(pulse ? 0 : 0.9)
            LetterPin(letter: "A", size: 46, big: true)
        }
        .onAppear { withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true } }
    }
}
