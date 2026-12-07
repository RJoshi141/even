import Charts
import SwiftUI

/// Everything below the sign, in one scroll: the hills, what to watch for, and every step.
/// In Reach: how to read the ring, and the stations you can get to.
struct DetailsSheet: View {
    let plan: Plan
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if plan.mode == .route, let route = plan.route, let res = plan.response {
                    if !route.reachesDestination, let gap = route.gapM {
                        note("It stops \(Format.distance(gap)) short of \(plan.destination.name): that's the closest point within your limits.")
                    }
                    if !plan.transit.isEmpty { TransitSection(plan: plan) }
                    hills(route, res.profile)
                    watch(route, res)
                    stepList(route)
                } else if plan.mode == .reach {
                    reachKey
                    stationList
                }
            }
            .padding(20)
        }
        .scrollIndicators(.hidden)
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationBackground(Color.darkPanel)
        .presentationDragIndicator(.visible)
        .environment(\.colorScheme, .dark)
        .onDisappear { plan.hover = nil; plan.highlightStation = nil }
    }

    private func head(_ title: String, hint: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.even(.headline)).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
            Spacer()
            if let hint { Text(hint).font(.even(.caption)).foregroundStyle(Color.darkMute) }
        }
    }

    private func note(_ t: String) -> some View {
        Text(t).font(.even(.subheadline)).foregroundStyle(.white)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.darkRaised, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: hills

    private func hills(_ route: Route, _ lim: Profile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("The hills on the way").font(.even(.headline)).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                Spacer()
                HStack(spacing: 6) {
                    Rectangle().stroke(style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 18, height: 1.5)
                    Text("Your limits").font(.even(.caption))
                }
                .foregroundStyle(Color.darkMute)
                .accessibilityHidden(true)
            }
            HillChart(route: route, profile: lim) { plan.hover = $0 }
                .padding(12)
                .background(Color.darkRaised, in: RoundedRectangle(cornerRadius: 12))
            HStack {
                LetterPin(letter: "A", size: 18)
                Spacer()
                Text("drag along it to find the spot").font(.even(.caption)).foregroundStyle(Color.darkMute)
                Spacer()
                LetterPin(letter: "B", size: 18)
            }
            .accessibilityHidden(true)      // a drag hint; the chart speaks for itself
        }
    }

    // MARK: watch for

    private func watch(_ route: Route, _ res: RouteResponse) -> some View {
        let items = Copy.watchFor(route)
        return VStack(alignment: .leading, spacing: 10) {
            head("Watch for")
            FlowLayout(spacing: 8) {
                if items.isEmpty {
                    chip(AnyView(CurbMarker(kind: .ramp)), "Every curb is ramped")
                } else {
                    ForEach(items, id: \.self) { it in chip(watchIcon(it.glyph), it.text) }
                }
            }
            if let why = Copy.avoided(res) {
                Text(why).font(.even(.subheadline)).foregroundStyle(Color.darkMute)
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) { Rectangle().fill(Color.blueLit).frame(width: 3) }
            }
        }
    }

    /// the same marks as on the map, so a chip and the spot it's about look alike
    private func watchIcon(_ glyph: String) -> AnyView {
        switch glyph {
        case "≡": AnyView(StairsGlyph(size: 16).foregroundStyle(Color.signRed))
        case "×": AnyView(CurbMarker(kind: .barrier))
        case "!": AnyView(CurbMarker(kind: .poorRamp))
        default: AnyView(CurbMarker(kind: .unknown))
        }
    }

    private func chip(_ icon: AnyView, _ text: String) -> some View {
        HStack(spacing: 7) {
            icon.frame(width: 18, height: 18)
            Text(text).font(.even(.footnote, .semibold)).foregroundStyle(.white)
        }
        .padding(.leading, 6).padding(.trailing, 10).padding(.vertical, 5)
        .background(Color.darkRaised, in: Capsule())
        .accessibilityElement(children: .combine)
    }

    // MARK: steps

    private func stepList(_ route: Route) -> some View {
        let steps = route.steps ?? []
        return VStack(alignment: .leading, spacing: 10) {
            head("Step by step", hint: "tap a step to see it")
            if steps.isEmpty {
                Text("You're already there. Pick a different start or destination.").foregroundStyle(Color.darkMute)
            }
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    Button {
                        plan.hover = step.coordinate
                        plan.fly(to: step.coordinate)
                        dismiss()
                    } label: { StepRow(step: step, first: i == 0, last: i == steps.count - 1) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Step \(i + 1) of \(steps.count). \(step.instruction). \(StepRow.detail(step))")
                }
            }
        }
    }

    // MARK: reach

    private var reachKey: some View {
        VStack(alignment: .leading, spacing: 10) {
            head("How to read the ring")
            FlowLayout(spacing: 8) {
                keyChip(AnyView(Capsule().fill(.white).frame(width: 22, height: 4)), "You can get here")
                keyChip(AnyView(HStack(spacing: 2) { ForEach(0..<5, id: \.self) { _ in Circle().fill(.white).frame(width: 3, height: 3) } }),
                        "Hill, steps or no ramp")
                keyChip(AnyView(Text("\(plan.minutes)").font(.evenFixed(10, .bold)).foregroundStyle(.white)
                    .frame(width: 22, height: 22).background(Color.riso, in: Circle())), "Turn the dial on the map")
            }
        }
    }

    private func keyChip(_ sw: AnyView, _ text: String) -> some View {
        HStack(spacing: 8) { sw; Text(text).font(.even(.footnote, .semibold)).foregroundStyle(.white) }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.darkRaised, in: Capsule())
    }

    private var stationList: some View {
        let reached = plan.stations.filter(\.reached).sorted { ($0.minutes ?? 0) < ($1.minutes ?? 0) }
        return VStack(alignment: .leading, spacing: 10) {
            head("Stations within reach", hint: "tap to see, then route")
            if reached.isEmpty {
                Text("None yet. Give it a few more minutes.").font(.even(.subheadline)).foregroundStyle(Color.darkMute)
            }
            ForEach(reached) { s in
                let lit = plan.highlightStation == s.id
                HStack(spacing: 12) {
                    Button {
                        plan.highlightStation = lit ? nil : s.id
                        if !lit { plan.fly(to: [s.station.point.lon, s.station.point.lat]) }
                    } label: {
                        HStack(spacing: 12) {
                            Circle().fill(lit ? Color.brand : Color.white).frame(width: 14, height: 14)
                                .overlay(Circle().stroke(Color.darkPanel, lineWidth: 2))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.station.name).font(.even(.subheadline, .bold)).foregroundStyle(.white)
                                Text(s.station.lines).font(.even(.caption)).foregroundStyle(Color.darkMute)
                            }
                            Spacer(minLength: 4)
                            Text("\(s.minutes ?? 0) min").font(.even(.subheadline, .bold)).monospacedDigit().foregroundStyle(.white)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(s.station.name), \(s.minutes ?? 0) minutes. Show on the map")
                    Button {
                        plan.highlightStation = nil
                        plan.routeTo(s.station)
                        dismiss()
                    } label: {
                        Label("Route", systemImage: "chevron.right").labelStyle(TrailingIcon())
                            .font(.even(.footnote, .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 10).frame(height: 32)
                            .background(Color.brand, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Route to \(s.station.name)")
                }
                .padding(12)
                .background(lit ? Color.brand.opacity(0.22) : Color.darkRaised, in: RoundedRectangle(cornerRadius: 10))
                .animation(.snappy(duration: 0.2), value: lit)
            }
        }
    }
}

private struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.title; configuration.icon }
    }
}

// MARK: - one step on the line

struct StepRow: View {
    let step: Step
    let first: Bool
    let last: Bool

    static func detail(_ s: Step) -> String {
        [s.lengthM > 0 ? Format.distance(s.lengthM) : nil, s.detail].compactMap { $0 }.joined(separator: " · ")
    }

    private var icon: String {
        switch step.maneuver {
        case "slight_left": "arrow.up.left"
        case "slight_right": "arrow.up.right"
        case "left": "arrow.turn.up.left"
        case "right": "arrow.turn.up.right"
        case "sharp_left": "arrow.uturn.left"
        case "sharp_right": "arrow.uturn.right"
        case "cross": "arrow.left.arrow.right"
        default: "arrow.up"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .top) {
                // the line runs through every stop, like a transit map
                if !(first && last) {
                    Rectangle().fill(Color.white.opacity(0.25)).frame(width: 4)
                        .frame(maxHeight: last ? 18 : .infinity, alignment: .top)
                        .padding(.top, first ? 18 : 0)
                }
                Group {
                    if step.maneuver == "start" { LetterPin(letter: "A", size: 32) }
                    else if step.maneuver == "arrive" { LetterPin(letter: "B", size: 32) }
                    else {
                        Image(systemName: icon).font(.system(size: 13, weight: .heavy)).foregroundStyle(Color.risoInk)
                            .frame(width: 30, height: 30).background(Color.white, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(.top, 2)
            }
            .frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(step.instruction).font(.even(.subheadline, .semibold)).foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                if !Self.detail(step).isEmpty {
                    HStack(spacing: 6) {
                        if step.lengthM > 0 { Circle().fill(step.slope.color).frame(width: 8, height: 8) }
                        Text(Self.detail(step)).font(.even(.caption)).foregroundStyle(Color.darkMute)
                    }
                }
            }
            .padding(.vertical, 8)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }
}

// MARK: - the hill chart

/// Grade along the route, with dashed lines at your limits. Drag along it and the spot lights up on the map.
struct HillChart: View {
    let route: Route
    let profile: Profile
    var onHover: ([Double]?) -> Void
    @State private var at: Double?

    private struct Bar: Identifiable { let id: Int; let start, end, grade: Double; let color: Color }

    private var bars: [Bar] {
        var x = 0.0
        return route.segments.enumerated().map { i, s in
            defer { x += s.lengthM }
            return Bar(id: i, start: x, end: x + max(s.lengthM, 1), grade: min(max(s.grade, -16), 16), color: s.slope.color)
        }
    }

    private var total: Double { max(route.segments.reduce(0) { $0 + $1.lengthM }, 1) }
    private var top: Double { min(16, max(profile.maxUphill, route.segments.map(\.grade).max() ?? 0) + 2) }
    private var bottom: Double { min(16, max(profile.maxDownhill, -(route.segments.map(\.grade).min() ?? 0)) + 2) }

    /// the point on the route a given distance along it
    private func point(at d: Double) -> [Double]? {
        var left = d
        for (i, s) in route.segments.enumerated() {
            if left > s.lengthM && i < route.segments.count - 1 { left -= s.lengthM; continue }
            let c = s.coordinates
            guard c.count > 1 else { return c.first }
            let lens = (1..<c.count).map { Geo.dist(c[$0 - 1], c[$0]) }
            var t = min(max(left / max(s.lengthM, 0.01), 0), 1) * lens.reduce(0, +)
            for k in 0..<lens.count {
                if t <= lens[k] || k == lens.count - 1 {
                    let f = lens[k] > 0 ? min(1, max(0, t / lens[k])) : 0
                    return [c[k][0] + (c[k + 1][0] - c[k][0]) * f, c[k][1] + (c[k + 1][1] - c[k][1]) * f]
                }
                t -= lens[k]
            }
        }
        return route.segments.last?.coordinates.last
    }

    var body: some View {
        Chart {
            RuleMark(y: .value("Flat", 0.0)).foregroundStyle(Color.white.opacity(0.2))
            ForEach(bars) { b in
                RectangleMark(xStart: .value("Start", b.start), xEnd: .value("End", b.end),
                              yStart: .value("Base", 0.0), yEnd: .value("Grade", b.grade))
                    .foregroundStyle(b.color)
            }
            RuleMark(y: .value("Uphill limit", profile.maxUphill))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3])).foregroundStyle(Color.white.opacity(0.7))
            RuleMark(y: .value("Downhill limit", -profile.maxDownhill))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3])).foregroundStyle(Color.white.opacity(0.7))
            if let at {
                RuleMark(x: .value("Here", at)).foregroundStyle(Color.blueLit).lineStyle(StrokeStyle(lineWidth: 2))
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartXScale(domain: 0...total)
        .chartYScale(domain: -bottom...top)
        .frame(height: 96)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            guard let frame = proxy.plotFrame else { return }
                            let x = v.location.x - geo[frame].origin.x
                            guard let d: Double = proxy.value(atX: x) else { return }
                            let clamped = min(max(d, 0), total)
                            at = clamped
                            onHover(point(at: clamped))
                        }
                        .onEnded { _ in at = nil; onHover(nil) })
            }
        }
        .sensoryFeedback(.selection, trigger: at.map { Int($0 / 25) })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Slope along the route")
        .accessibilityValue(spoken)
    }

    private var spoken: String {
        let over = route.segments.filter { $0.slope == .over }.reduce(0) { $0 + $1.lengthM }
        let up = route.segments.map(\.grade).max() ?? 0, down = -(route.segments.map(\.grade).min() ?? 0)
        let steepest = "Steepest climb \(Format.percent(max(0, up))), steepest drop \(Format.percent(max(0, down)))"
        if over == 0 { return "Stays within your limits the whole way. \(steepest)" }
        return "\(Int((over / total * 100).rounded())) percent of the way is over your limits. \(steepest)"
    }
}

// MARK: - chips that wrap

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
                x += s.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for i in subviews.indices {
            let s = subviews[i].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty && rows[rows.count - 1].width + spacing + s.width > width { rows.append(Row()) }
            var r = rows[rows.count - 1]
            r.width += (r.items.isEmpty ? 0 : spacing) + s.width
            r.height = max(r.height, s.height)
            r.items.append(i)
            rows[rows.count - 1] = r
        }
        return rows
    }
}
