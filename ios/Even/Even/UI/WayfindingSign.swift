import SwiftUI

/// The answer, like the wayfinding sign in a station: which way, how long, and three line bullets.
/// Every bullet and the status open a short explainer when tapped.
struct WayfindingSign: View {
    let plan: Plan
    var onDetails: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if plan.mode == .route {
                if let route = plan.route, let res = plan.response { routeSign(route, res.profile) }
                else { status }
            } else {
                reachSign
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.darkPanel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .top) {
            Color.brand.frame(height: 6)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14))
        }
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var status: some View {
        if let e = plan.loadError ?? plan.routeError {
            Label(e, systemImage: "exclamationmark.triangle.fill").font(.even(.subheadline, .semibold)).foregroundStyle(.white)
        } else {
            HStack(spacing: 10) { ProgressView(); Text("Finding a way…").foregroundStyle(Color.darkMute) }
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
        let steps = (route.steps ?? []).filter { $0.maneuver != "arrive" }.count
        HStack(alignment: .center, spacing: 12) {
            arrowTile { Image(systemName: "arrow.up").rotationEffect(.degrees(heading(route))) }
            VStack(alignment: .leading, spacing: 0) {
                small("To")
                Text(plan.destination.name).font(.even(.title3, .bold)).foregroundStyle(.white).lineLimit(2)
            }
            Spacer(minLength: 4)
            Explained(!route.reachesDestination
                      ? "Nothing within your limits reaches \(plan.destination.name) all the way. This route takes you as close as it can, then shows how far is left."
                      : route.fitsProfile
                      ? "Every slope on this route is within your limits, with no steps, and every curb has a ramp where you need one."
                      : "Even could not find a way that keeps to all your limits. The details say which one this route breaks, and where.") {
                statusPill(st.0, st.1, st.2)
            }
        }
        VStack(alignment: .leading, spacing: 0) {
            Text(Format.duration(s.durationS))
                .font(.evenFixed(46, .bold)).tracking(-1.5).foregroundStyle(.white)
                .contentTransition(.numericText()).id("\(s.durationS)|\(plan.preset)")
                .transition(.push(from: .bottom))
            Text("\(Format.distance(s.distanceM)) · \(steps) \(steps == 1 ? "step" : "steps")")
                .font(.even(.subheadline, .semibold)).monospacedDigit().foregroundStyle(Color.darkMute)
        }
        .animation(.snappy, value: s.durationS)
        HStack(alignment: .top, spacing: 8) {
            bullet(slopeTone(s.maxUphill, lim.maxUphill), String(format: "%.1f", s.maxUphill), "Max\nclimb %",
                   "The steepest uphill stretch on the route, as a grade: \(String(format: "%.1f", s.maxUphill)) ft up for every 100 ft along. Your limit is \(Int(lim.maxUphill))%. Green is under 3%, amber is within your limit, red is over it.")
            bullet(slopeTone(s.maxDownhill, lim.maxDownhill), String(format: "%.1f", s.maxDownhill), "Max\ndrop %",
                   "The steepest downhill stretch, \(String(format: "%.1f", s.maxDownhill))%. Downhill is scored on its own because steep descents are hard to control. Your limit is \(Int(lim.maxDownhill))%.")
            bullet(s.steps > 0 && lim.avoidSteps ? .bad : .ok, "\(s.steps)", "Steps on\nthe way",
                   s.steps > 0 ? "This route has \(s.steps) set\(s.steps > 1 ? "s" : "") of stairs or steps, because there was no step-free way within your limits."
                               : "No stairs or steps anywhere on this route.")
        }
        detailsButton("Hills, curbs and steps")
    }

    // MARK: reach

    @ViewBuilder private var reachSign: some View {
        let r = plan.reach
        let reached = plan.stations.filter(\.reached).count
        let pct = r?.percent ?? 0
        let tone: Tone = pct >= 75 ? .ok : pct >= 45 ? .mid : .bad
        HStack(alignment: .center, spacing: 12) {
            arrowTile { Image(systemName: "circle.dotted.circle") }
            VStack(alignment: .leading, spacing: 0) {
                small("From")
                Text(plan.origin.name).font(.even(.title3, .bold)).foregroundStyle(.white).lineLimit(2)
            }
            Spacer(minLength: 4)
            Explained("Of all the sidewalks and crosswalks inside the ring, \(pct)% are ones you can get to in \(plan.minutes) minutes within your limits. The ring is how far you'd get on flat, open ground. The rest is cut off by hills, steps or missing ramps, or the detour around them takes too long.") {
                statusPill(tone, "\(pct)", "% in reach")
            }
        }
        VStack(alignment: .leading, spacing: 0) {
            Text("\(plan.minutes) min")
                .font(.evenFixed(46, .bold)).tracking(-1.5).foregroundStyle(.white)
                .contentTransition(.numericText(value: Double(plan.minutes)))
            Text("max \(plan.preset.verb) · up to \(r.map { Format.distance($0.radiusM) } ?? "–")")
                .font(.even(.subheadline, .semibold)).monospacedDigit().foregroundStyle(Color.darkMute)
        }
        .animation(.snappy, value: plan.minutes)
        Slider(value: Binding(get: { Double(plan.minutes) }, set: { plan.setMinutes(Int($0.rounded())) }),
               in: Double(Plan.reachMin)...Double(Plan.reachMax), step: 1)
            .tint(.blueLit)
            .accessibilityLabel("Minutes of travel")
            .accessibilityValue("\(plan.minutes) minutes")
        HStack(alignment: .top, spacing: 8) {
            bullet(.info, r.map { "\(Int(($0.sidewalkM / 1609.344).rounded()))" } ?? "–", "Miles of path\nyou can use",
                   "The total length of sidewalk and crosswalk you can reach in \(plan.minutes) minutes, the inked lines on the map. Sidewalks on both sides of a street count separately.")
            bullet(.ink, "\(reached)", "\(reached == 1 ? "Station" : "Stations")\nin reach",
                   "BART, Muni Metro and Caltrain stations you can get to within your limits in \(plan.minutes) minutes. They turn black on the map. Pick one in the details to route there.")
            Spacer(minLength: 0)
        }
        detailsButton("Stations and how to read the ring")
    }

    // MARK: parts

    private func small(_ t: String) -> some View {
        Text(t).font(.evenFixed(11, .bold)).tracking(1.4).textCase(.uppercase).foregroundStyle(Color.darkMute)
    }

    private func arrowTile<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c().font(.system(size: 22, weight: .heavy)).foregroundStyle(.white)
            .frame(width: 46, height: 46)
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

    private func bullet(_ tone: Tone, _ value: String, _ label: String, _ tip: String) -> some View {
        Explained(tip) {
            HStack(spacing: 8) {
                Text(value).font(.evenFixed(15, .bold)).monospacedDigit()
                    .foregroundStyle(tone.text)
                    .frame(width: 44, height: 44)
                    .background(tone.color, in: Circle())
                    .contentTransition(.numericText())
                Text(label).font(.evenFixed(11, .bold)).textCase(.uppercase).lineSpacing(0)
                    .foregroundStyle(Color.darkMute).fixedSize()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityLabel("\(value) \(label.replacingOccurrences(of: "\n", with: " "))")
    }

    private func detailsButton(_ title: String) -> some View {
        Button(action: onDetails) {
            HStack {
                Text(title).font(.even(.subheadline, .bold))
                Spacer()
                Image(systemName: "chevron.up").font(.system(size: 13, weight: .heavy))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).frame(height: 46)
            .background(Color.brand, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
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
