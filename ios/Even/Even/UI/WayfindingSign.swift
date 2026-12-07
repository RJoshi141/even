import SwiftUI

/// The answer, like the wayfinding sign in a station: which way, how long, and three line bullets.
/// Every bullet and the status open a short explainer when tapped.
struct WayfindingSign: View {
    let plan: Plan
    var onDetails: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if plan.mode == .route {
                if let j = plan.chosenJourney {
                    transitSign(j)
                } else if let route = plan.route, let res = plan.response {
                    routeSign(route, res.profile)
                    if let best = plan.transit.first {
                        TransitHint(journey: best, elevatorOut: !plan.elevatorWarnings(best).isEmpty) { plan.choose(0) }
                    }
                    else if let better = plan.betterStart { boxedIn(better.meters) }
                }
                else { status }
            } else {
                reachSign
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.darkPanel)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var status: some View {
        if let e = plan.loadError ?? plan.routeError {
            Label(e, systemImage: "exclamationmark.triangle.fill").font(.even(.subheadline, .semibold)).foregroundStyle(.white)
        } else {
            HStack(spacing: 10) { ProgressView(); Text("Finding a way…").foregroundStyle(Color.darkMute) }
                .accessibilityElement(children: .combine)
        }
    }

    // MARK: route

    private enum Tone { case ok, mid, bad, info, ink
        var color: Color {
            switch self {
            case .ok: Color(hex: 0x22A559)
            case .mid: Color(hex: 0xE0A100)
            case .bad: .signRed
            case .info: .brand
            case .ink: .white
            }
        }
        var text: Color { self == .ink || self == .mid ? .black : .white }
    }

    private func slopeTone(_ v: Double, _ limit: Double) -> Tone { v > limit ? .bad : v < 3 ? .ok : .mid }

    /// compass heading from the start of the route to its end, so the arrow points the way
    private func heading(_ r: Route) -> Double {
        guard let a = r.segments.first?.coordinates.first, let b = r.segments.last?.coordinates.last else { return 0 }
        let lat = (a[1] + b[1]) / 2 * .pi / 180
        return atan2((b[0] - a[0]) * cos(lat), b[1] - a[1]) * 180 / .pi
    }

    @ViewBuilder
    private func routeSign(_ route: Route, _ lim: Profile) -> some View {
        let s = route.summary
        let st: (Tone, String, String) = !route.reachesDestination ? (.mid, "!", "Gets close")
            : route.fitsProfile ? (.ok, "✓", "Fits you") : (.bad, "!", "Over limits")
        HStack(alignment: .center, spacing: 12) {
            arrowTile { Image(systemName: "arrow.up").rotationEffect(.degrees(heading(route))) }
            VStack(alignment: .leading, spacing: 0) {
                Text(Format.duration(s.durationS))
                    .font(.evenFixed(32, .bold)).tracking(-1).foregroundStyle(.white)
                    .contentTransition(.numericText())
                Text(Format.distance(s.distanceM))
                    .font(.even(.caption, .semibold)).monospacedDigit().foregroundStyle(Color.darkMute)
            }
            .animation(.snappy, value: s.durationS)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            Explained(!route.reachesDestination
                      ? (plan.betterStart != nil
                         ? "Every way off this spot is steeper than your limits, so the route can barely start. Move A to the spot below, or get help down the first stretch."
                         : "Nothing within your limits reaches \(plan.destination.name) all the way. This route takes you as close as it can, then shows how far is left.")
                      : route.fitsProfile
                      ? "Every slope on this route is within your limits, with no steps, and every curb has a ramp where you need one."
                      : "Even could not find a way that keeps to all your limits. The details say which one this route breaks, and where.") {
                statusPill(st.0, st.1, st.2)
            }
            .accessibilityLabel(st.2)
        }
        HStack(spacing: 6) {
            bullet(slopeTone(s.maxUphill, lim.maxUphill), String(format: "%.1f%%", s.maxUphill), AnyView(SlopeGlyph(way: .up)),
                   "Steepest climb \(String(format: "%.1f", s.maxUphill)) percent",
                   "The steepest uphill stretch on the route, as a grade: \(String(format: "%.1f", s.maxUphill)) ft up for every 100 ft along. Your limit is \(Int(lim.maxUphill))%. Green is under 3%, amber is within your limit, red is over it.")
            bullet(slopeTone(s.maxDownhill, lim.maxDownhill), String(format: "%.1f%%", s.maxDownhill), AnyView(SlopeGlyph(way: .down)),
                   "Steepest drop \(String(format: "%.1f", s.maxDownhill)) percent",
                   "The steepest downhill stretch, \(String(format: "%.1f", s.maxDownhill))%. Downhill is scored on its own because steep descents are hard to control. Your limit is \(Int(lim.maxDownhill))%.")
            bullet(s.steps > 0 && lim.avoidSteps ? .bad : .ok, "\(s.steps)", AnyView(StairsGlyph()),
                   s.steps == 0 ? "No stairs" : "\(s.steps) sets of stairs",
                   s.steps > 0 ? "This route has \(s.steps) set\(s.steps > 1 ? "s" : "") of stairs or steps, because there was no step-free way within your limits."
                               : "No stairs or steps anywhere on this route.")
            detailsButton("Hills, curbs and steps")
        }
    }

    // MARK: boxed in

    private func boxedIn(_ meters: Double) -> some View {
        Button { plan.useBetterStart() } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("A is boxed in by hills").font(.even(.subheadline, .bold)).foregroundStyle(.white)
                    Text("Start \(Format.distance(meters)) away, where your limits work all the way")
                        .font(.even(.caption)).foregroundStyle(Color.darkMute).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Text("Move A").font(.even(.footnote, .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Color.brand, in: Capsule())
            }
            .padding(10)
            .background(Color.darkRaised, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("A is boxed in by hills. Move A \(Format.distance(meters)) to where your limits work all the way")
    }

    // MARK: transit trip on the map

    @ViewBuilder
    private func transitSign(_ j: TransitJourney) -> some View {
        let walkMin = j.legs.reduce(0.0) { sum, leg in
            if case let .walk(_, secs, _) = leg { return sum + secs } else { return sum }
        } / 60
        HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 4) { ForEach(Array(j.rides.enumerated()), id: \.offset) { _, r in LineBadge(line: r.line, size: 30) } }
            VStack(alignment: .leading, spacing: 0) {
                Text("\(j.minutes) min")
                    .font(.evenFixed(32, .bold)).tracking(-1).foregroundStyle(.white)
                    .contentTransition(.numericText())
                Text("Leave \(TransitFormat.clock(j.departs)) · arrive \(TransitFormat.clock(j.arrives))")
                    .font(.even(.caption, .semibold)).monospacedDigit().foregroundStyle(Color.darkMute)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            Button { plan.choose(nil) } label: {
                Text("Walk instead").font(.even(.footnote, .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(Color.darkRaised, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        HStack(spacing: 6) {
            bullet(.info, "\(j.rides.count)", AnyView(Image(systemName: j.usesBART || j.rides.contains { $0.line.type != 3 } ? "tram.fill" : "bus.fill").font(.system(size: 14, weight: .bold))),
                   j.rides.count == 1 ? "One ride" : "\(j.rides.count) rides",
                   j.rides.count == 1 ? "One bus or train, no transfers." : "Two rides with one transfer. Transfers inside a station allow time for the elevators.")
            bullet(.ok, "\(max(1, Int(walkMin.rounded()))) min", AnyView(MovingPresetIcon(preset: plan.preset, size: 18)),
                   "\(max(1, Int(walkMin.rounded()))) minutes to \(plan.preset.verb)",
                   "Minutes you'll \(plan.preset.verb) in all, to the first stop, between rides and from the last stop. Every part stays within your limits.")
            detailsButton("Every leg of the trip")
        }
        let warn = plan.elevatorWarnings(j)
        if !warn.isEmpty {
            ElevatorBanner(level: .out, title: "Elevator out", lines: warn, note: "Use another entrance", compact: true)
                .padding(.trailing, 3)
        }
    }

    // MARK: reach

    @ViewBuilder private var reachSign: some View {
        let r = plan.reach
        let reached = plan.stations.filter(\.reached).count
        let pct = r?.percent ?? 0
        let tone: Tone = pct >= 75 ? .ok : pct >= 45 ? .mid : .bad
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(plan.minutes) min")
                    .font(.evenFixed(32, .bold)).tracking(-1).foregroundStyle(.white)
                    .contentTransition(.numericText(value: Double(plan.minutes)))
                Text("max \(plan.preset.verb) · up to \(r.map { Format.distance($0.radiusM) } ?? "–")")
                    .font(.even(.caption, .semibold)).monospacedDigit().foregroundStyle(Color.darkMute)
            }
            .animation(.snappy, value: plan.minutes)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            Explained("Of all the sidewalks and crosswalks inside the ring, \(pct)% are ones you can get to in \(plan.minutes) minutes within your limits. The ring is how far you'd get on flat, open ground. The rest is cut off by hills, steps or missing ramps, or the detour around them takes too long.") {
                statusPill(tone, "\(pct)", "% in reach")
            }
            .accessibilityLabel("\(pct) percent of paths in reach")
        }
        HStack(spacing: 6) {
            let miles = r.map { "\(Int(($0.sidewalkM / 1609.344).rounded()))" } ?? "–"
            bullet(.info, "\(miles) mi", AnyView(Image(systemName: "point.topleft.down.to.point.bottomright.curvepath").font(.system(size: 14, weight: .bold))),
                   "\(miles) miles of path you can reach",
                   "The total length of sidewalk and crosswalk you can reach in \(plan.minutes) minutes, the inked lines on the map. Sidewalks on both sides of a street count separately.")
            bullet(.ink, "\(reached)", AnyView(Image(systemName: "tram.fill").font(.system(size: 14, weight: .bold))),
                   "\(reached) \(reached == 1 ? "station" : "stations") in reach",
                   "BART, Muni Metro and Caltrain stations you can get to within your limits in \(plan.minutes) minutes. They turn black on the map. Open the details to route to one.")
            detailsButton("Stations and how to read the ring")
        }
    }

    // MARK: parts

    private func small(_ t: String) -> some View {
        Text(t).font(.evenFixed(11, .bold)).tracking(1.4).textCase(.uppercase).foregroundStyle(Color.darkMute)
    }

    private func arrowTile<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c().font(.system(size: 22, weight: .heavy)).foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Color.brand, in: RoundedRectangle(cornerRadius: 9))
            .animation(.spring(duration: 0.5, bounce: 0.3), value: plan.destination.id)
            .accessibilityHidden(true)
    }

    private func statusPill(_ tone: Tone, _ mark: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Text(mark).font(.evenFixed(12, .bold)).monospacedDigit()
                .foregroundStyle(tone.text)
                .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20)
                .background(tone.color, in: Capsule())
            Text(text).font(.even(.footnote, .bold)).foregroundStyle(.white)
        }
        .padding(.leading, 4).padding(.trailing, 10).padding(.vertical, 4)
        .background(Color.darkRaised, in: Capsule())
    }

    /// An icon for what it is (a climb, a drop, stairs), then the number in its traffic-light pill.
    private func bullet(_ tone: Tone, _ value: String, _ icon: AnyView, _ spoken: String, _ tip: String) -> some View {
        Explained(tip) {
            HStack(spacing: 5) {
                icon.foregroundStyle(Color.darkMute).frame(width: 20, height: 20)
                Text(value).font(.evenFixed(13, .bold)).monospacedDigit()
                    .foregroundStyle(tone.text)
                    .padding(.horizontal, 8)
                    .frame(minWidth: 30, minHeight: 30)
                    .background(tone.color, in: Capsule())
                    .contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityLabel(spoken)
    }

    private func detailsButton(_ title: String) -> some View {
        Button(action: onDetails) {
            HStack(spacing: 4) {
                Text("Details").font(.even(.footnote, .bold))
                Image(systemName: "chevron.up").font(.system(size: 11, weight: .heavy))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).frame(height: 36)
            .background(Color.brand, in: Capsule())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Anything with a short explainer: tap to open it in a small popover, even on iPhone.
struct Explained<Label: View>: View {
    let text: String
    @ViewBuilder let label: Label
    @State private var open = false

    init(_ text: String, @ViewBuilder label: () -> Label) {
        self.text = text
        self.label = label()
    }

    var body: some View {
        Button { open = true } label: { label.contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityHint(text)
            .popover(isPresented: $open, arrowEdge: .bottom) {
                Text(text)
                    .font(.even(.footnote))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 260, alignment: .leading)
                    .padding(14)
                    .presentationCompactAdaptation(.popover)
                    .presentationBackground(Color.darkRaised)
            }
    }
}
