import SwiftUI
import UIKit

/// The map and everything drawn on it: the two plates, the ring, A and B, stations and markers.
struct MapStage: View {
    let plan: Plan
    let controller: RisoMapController
    let insets: UIEdgeInsets          // the space the cards leave free, for fitting the ring
    let slopeLayer: Bool
    let stopsLayer: Bool
    var parkingLayer = false
    @State private var reachAngle: Double = 40

    var body: some View {
        ZStack {
            RisoMap(controller: controller)
            MapMarks(plan: plan, controller: controller, stopsLayer: stopsLayer, parkingLayer: parkingLayer, reachAngle: $reachAngle)
        }
        .coordinateSpace(.named("map"))
        .ignoresSafeArea()
        .onAppear {
            controller.onTap = { plan.tap($0) }
            pushData()
            pushRing()
            controller.liftChrome(above: insets)
        }
        .onChange(of: insets.bottom) { controller.liftChrome(above: insets) }
        .onChange(of: plan.revision) { pushData() }
        .onChange(of: slopeLayer) { pushNetwork() }
        .onChange(of: ringKey) {
            pushRing()
            // when the ring outgrows the space (more minutes), ease out to fit it
            guard plan.ringDrag == nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                if plan.ringDrag == nil && controller.ringOutgrows(insets) { controller.fitRing(padding: insets) }
            }
        }
        .onChange(of: plan.fitToken) {
            DispatchQueue.main.async { controller.fitRing(padding: insets) }
        }
        .onChange(of: plan.flyTo?.n) { if let f = plan.flyTo { controller.fly(to: f.point) } }
    }

    // MARK: the ring

    /// Route: a circle around A, B and the route. Reach: centered on A, as far as you'd go on the flat.
    private var ring: (center: GeoPoint, meters: Double)? {
        if plan.mode == .reach {
            guard let r = plan.reach else { return nil }
            return (plan.origin.point, plan.ringDrag?.meters ?? r.radiusM)
        }
        var pts = [[plan.origin.point.lon, plan.origin.point.lat], [plan.destination.point.lon, plan.destination.point.lat]]
        if let j = plan.chosenJourney {
            pts += j.allCoordinates
        } else {
            guard let route = plan.route else { return nil }
            for s in route.segments { pts += s.coordinates }
        }
        let lons = pts.map { $0[0] }, lats = pts.map { $0[1] }
        let c = [(lons.min()! + lons.max()!) / 2, (lats.min()! + lats.max()!) / 2]
        let far = pts.map { Geo.dist(c, $0) }.max() ?? 0
        return (GeoPoint(lat: c[1], lon: c[0]), far * 1.08 + 45)
    }

    private var ringKey: String {
        guard let r = ring else { return "none" }
        return "\(r.center.lat),\(r.center.lon),\(Int(r.meters)),\(plan.ringDrag == nil)"
    }

    private func pushRing() {
        let r = ring
        controller.setRing(center: r?.center, meters: r?.meters ?? 0, exact: plan.ringDrag != nil)
    }

    // MARK: data into the map's sources

    private func pushData() {
        let journey = plan.mode == .route ? plan.chosenJourney : nil
        let route = plan.mode == .route && journey == nil ? plan.route : nil
        let segments = journey?.walkSegments ?? route?.segments ?? []
        let steps = journey?.walkSteps ?? route?.steps ?? []
        controller.setLines("route", segments.map { ($0.coordinates, ["slope": $0.slope.rawValue]) })
        controller.setPoints("stops", steps
            .filter { $0.maneuver != "start" && $0.maneuver != "arrive" }
            .map { ($0.coordinate, ["cross": $0.maneuver == "cross" ? "yes" : "no"]) })
        // rides in their line's color, with a ring where you get on and off
        let rides = journey?.ridePaths ?? []
        controller.setLines("ride", rides.map { ($0.path, ["color": $0.color]) })
        controller.setPoints("ride-stops", rides.flatMap { r in [r.path.first, r.path.last].compactMap { $0 }.map { ($0, [String: Any]()) } })
        if let route, !route.reachesDestination, let last = route.segments.last?.coordinates.last {
            controller.setLines("gap", [([last, [plan.destination.point.lon, plan.destination.point.lat]], [:])])
        } else {
            controller.setLines("gap", [])
        }
        controller.setLines("reach", (plan.reach?.reached ?? []).map { ($0, [:]) })
        controller.setLines("reach-blocked", (plan.reach?.blocked ?? []).map { ($0, [:]) })
        let inspected = plan.inspected?.found == true ? plan.inspected!.coordinates : []
        controller.setLines("inspect", inspected.isEmpty ? [] : [(inspected, [:])])
        pushNetwork()
    }

    private func pushNetwork() {
        guard slopeLayer, let router = plan.router else { controller.setLines("network", []); return }
        controller.setLines("network", router.network(plan.profile).map { ($0.1, ["cls": $0.0.rawValue]) })
    }
}

/// Everything placed by screen position. Re-renders whenever the map moves.
private struct MapMarks: View {
    let plan: Plan
    let controller: RisoMapController
    let stopsLayer: Bool
    let parkingLayer: Bool
    @Binding var reachAngle: Double

    static let stopsZoom = 15.5      // stops show from about a dozen blocks across
    static let maxStops = 200        // never more marks than this at once
    static let maxParking = 120
    static let parkingZoom = 15.5    // every blue zone in the ring from here; below it, the closest few

    var body: some View {
        let _ = controller.camera.n
        ZStack {
            Color.clear.allowsHitTesting(false)
            stopCrossings
            stopMarks
            parkingMarks
            if let ring = controller.ringOnScreen, ring.radius > 12, let labels {
                let angle = badgeAngle(ring)
                let badge = max(18, min(26, ring.radius / 8))
                RingRim(center: ring.center, radius: ring.radius, angle: angle, labels: labels, badgeSize: badge)
                Color.clear.frame(width: ring.radius * 2, height: ring.radius * 2)
                    .tourTarget(.ring).position(ring.center).allowsHitTesting(false)
                curbMarkers
                hillChips
                gapPin
                stationMarks(near: polar(ring.center, ring.radius, angle))
                badgeView(labels.badge, size: badge, ring: ring)
                    .position(polar(ring.center, ring.radius, angle))
            }
            if let t = plan.tapped {
                Circle().fill(Color.risoInk).frame(width: 14, height: 14)
                    .overlay(Circle().stroke(.white, lineWidth: 3))
                    .position(controller.point(for: t)).allowsHitTesting(false)
            }
            if let h = plan.hover {
                Circle().fill(Color.brand).frame(width: 18, height: 18)
                    .overlay(Circle().stroke(.white, lineWidth: 3))
                    .shadow(color: .black.opacity(0.3), radius: 2)
                    .position(controller.point(for: h)).allowsHitTesting(false)
            }
            pin(.origin)
            if plan.mode == .route { pin(.destination) }
        }
    }

    // MARK: ring words

    private var labels: RingLabels? {
        if plan.mode == .reach {
            guard let r = plan.reach else { return nil }
            let n = plan.stations.filter(\.reached).count
            return RingLabels(badge: "\(plan.minutes)", before: "MAX \(plan.preset.verb.uppercased())",
                              after: "MIN · \(Format.distance(plan.ringDrag?.meters ?? r.radiusM).uppercased())",
                              opposite: "● \(n) \(n == 1 ? "STATION" : "STATIONS") · \(r.percent)% OF PATHS")
        }
        if let j = plan.chosenJourney {
            return RingLabels(badge: "\(j.minutes)", before: "BY TRANSIT",
                              after: "MIN · LEAVE \(TransitFormat.clock(j.departs).uppercased())",
                              opposite: j.rides.map { $0.line.agency == 1 ? "BART" : $0.line.short.uppercased() }.joined(separator: " → "))
        }
        guard let route = plan.route else { return nil }
        let s = route.summary
        let ramps = s.steepRamps + s.poorRamps
        let issues = [ramps > 0 ? "■ \(ramps) RAMP\(ramps > 1 ? "S" : "") TO WATCH" : nil,
                      s.unknownCurbs > 0 ? "■ \(s.unknownCurbs) UNSURVEYED" : nil].compactMap { $0 }.joined(separator: "  ")
        return RingLabels(badge: "\(max(1, Int((s.durationS / 60).rounded())))",
                          before: !route.reachesDestination ? "GETS CLOSE" : route.fitsProfile ? "FITS YOU" : "OVER YOUR LIMITS",
                          after: "MIN · \(Format.distance(s.distanceM).uppercased())",
                          opposite: "UP \(String(format: "%.1f", s.maxUphill))% · DOWN \(String(format: "%.1f", s.maxDownhill))%"
                              + (issues.isEmpty ? "" : "  \(issues)"))
    }

    /// Reach: wherever the dial was last turned. Route: the side of the rim that keeps it off A and B.
    private func badgeAngle(_ ring: (center: CGPoint, radius: CGFloat)) -> Double {
        if plan.mode == .reach { return plan.ringDrag?.angle ?? reachAngle }
        // compass angles of the pins that sit out near the rim
        var pins: [Double] = []
        for place in [plan.origin.point, plan.destination.point] {
            let p = controller.point(for: place)
            let dx = Double(p.x - ring.center.x), dy = Double(p.y - ring.center.y)
            if (dx * dx + dy * dy).squareRoot() > Double(ring.radius) * 0.6 {
                pins.append(atan2(dx, -dy) * 180 / .pi)
            }
        }
        func gap(_ a: Double, _ b: Double) -> Double {
            let d = (a - b + 540).truncatingRemainder(dividingBy: 360) - 180
            return abs(d)
        }
        func clearance(_ a: Double) -> Double {
            var best = 360.0
            for p in pins { best = min(best, gap(a, p)) }
            return best
        }
        var best = 40.0
        for a in [-40.0, 65, -65] where clearance(a) > clearance(best) + 25 { best = a }
        return best
    }

    @ViewBuilder
    private func badgeView(_ text: String, size: CGFloat, ring: (center: CGPoint, radius: CGFloat)) -> some View {
        let badge = RingBadge(text: text, size: size, live: plan.mode == .reach)
        if plan.mode == .reach {
            badge
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("map"))
                    .onChanged { v in turnDial(to: v.location, ring: ring) }
                    .onEnded { _ in plan.ringDrag = nil })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Minutes of travel")
                .accessibilityValue("\(plan.minutes) minutes")
                .accessibilityAdjustableAction { dir in
                    switch dir {
                    case .increment: plan.setMinutes(plan.minutes + 1)
                    case .decrement: plan.setMinutes(plan.minutes - 1)
                    default: break
                    }
                }
        } else {
            badge.allowsHitTesting(false).accessibilityHidden(true)     // the sign below says the same
        }
    }

    /// The dial: the angle follows the finger round the rim, the distance from the center sets the time.
    private func turnDial(to loc: CGPoint, ring: (center: CGPoint, radius: CGFloat)) {
        guard let c = controller.ringCenter else { return }
        let dx = loc.x - ring.center.x, dy = loc.y - ring.center.y
        let d = max(4, hypot(dx, dy))
        let perMin = 60 * plan.profile.speedMps
        let meters = min(max(Double(d / controller.pointsPerMeter(at: c)), Double(Plan.reachMin) * perMin),
                         Double(Plan.reachMax) * perMin)
        let angle = Double(atan2(dx, -dy)) * 180 / .pi
        reachAngle = angle
        plan.ringDrag = (angle, meters)
        plan.setMinutes(Int((meters / perMin).rounded()))
    }

    // MARK: stops

    /// The stops on screen once you're zoomed in, plus the open one wherever it is.
    /// BART stations stay off in reach mode, where the station dots already show them.
    private var visibleStops: [TransitData.Mark] {
        let open = plan.stop?.mark
        guard stopsLayer, controller.zoom >= MapMarks.stopsZoom, let t = plan.transitData else { return open.map { [$0] } ?? [] }
        let v = controller.visible()
        let reach = plan.mode == .reach
        var out: [TransitData.Mark] = []
        for m in t.marks where m.point.lon >= v.w && m.point.lon <= v.e && m.point.lat >= v.s && m.point.lat <= v.n {
            if reach && t.stopAgency[m.id] == 1 { continue }
            out.append(m)
            if out.count == MapMarks.maxStops { break }
        }
        if let open, !out.contains(where: { $0.id == open.id }) { out.append(open) }
        return out
    }

    @ViewBuilder private var stopMarks: some View {
        let open = plan.stop?.mark.id
        ForEach(visibleStops) { m in
            let usable = plan.canBoard(m)
            let name = plan.transitData?.stopName[m.id] ?? ""
            Button { withAnimation(.snappy) { plan.openStop(m) } } label: {
                StopMark(rail: m.rail, usable: usable, lit: m.id == open, alert: !plan.alerts(for: m, local: true).isEmpty,
                         elevator: plan.elevatorFlag(m))
                    .frame(width: 32, height: 32)       // a finger-sized target around a small mark
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .position(controller.point(for: m.point))
            .accessibilityLabel("\(m.rail ? "Station" : "Bus stop"), \(name)\(plan.elevatorFlag(m) == nil ? "" : ", elevator out")\(usable ? "" : ", you can't board here")\(plan.alerts(for: m, local: true).isEmpty ? "" : ", has a Muni alert")")
            .accessibilityAddTraits(m.id == open ? .isSelected : [])
        }
    }

    // MARK: parking

    /// Blue zones inside the ring (on screen when there's none), nearest the target first.
    /// The open card's options always show, wherever they are.
    private var visibleParking: [BlueZones.Spot] {
        let shown = plan.parking?.options.map(\.spot) ?? []
        guard parkingLayer, let zones = plan.blueZones else { return shown }
        let t = plan.parkingTarget.point
        // zoomed out: just the few closest to the target, so the route stays readable
        guard controller.zoom >= MapMarks.parkingZoom else {
            let near = zones.near(t, within: Plan.parkingNearM).prefix(Plan.parkingOptions).map(\.spot)
            return near + shown.filter { s in !near.contains { $0.id == s.id } }
        }
        let v = controller.visible()
        let ring = controller.ringOnScreen
        var out = zones.spots.filter { s in
            guard s.lon >= v.w && s.lon <= v.e && s.lat >= v.s && s.lat <= v.n else { return false }
            guard let ring else { return true }
            let p = controller.point(for: s.point)
            return hypot(p.x - ring.center.x, p.y - ring.center.y) <= ring.radius
        }
        out.sort { Geo.dist([$0.lon, $0.lat], [t.lon, t.lat]) < Geo.dist([$1.lon, $1.lat], [t.lon, t.lat]) }
        out = Array(out.prefix(MapMarks.maxParking))
        for s in shown where !out.contains(where: { $0.id == s.id }) { out.append(s) }
        return out
    }

    @ViewBuilder private var parkingMarks: some View {
        let open = plan.parking?.spot.id
        ForEach(visibleParking) { s in
            Button { withAnimation(.snappy) { plan.openParking(s) } } label: {
                ParkingMark(lit: s.id == open, size: 16)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .position(controller.point(for: s.point))
            .accessibilityLabel("Blue zone parking, \(s.title)")
            .accessibilityAddTraits(s.id == open ? .isSelected : [])
        }
    }

    /// Around the open stop: each crosswalk's curbs, ramps included, so you can see how to reach it.
    @ViewBuilder private var stopCrossings: some View {
        if let s = plan.stop {
            ForEach(Array(s.crossings.enumerated()), id: \.offset) { _, c in
                CurbMarker(kind: curbKind(c.curb))
                    .position(controller.point(for: c.point))
                    .allowsHitTesting(false)
            }
        }
    }

    private func curbKind(_ c: Router.CurbState) -> CurbMarker.Kind {
        switch c {
        case .ramp: .ramp
        case .unknown: .unknown
        case .worn: .poorRamp
        case .none: .barrier
        }
    }

    // MARK: marks

    @ViewBuilder private var curbMarkers: some View {
        if plan.mode == .route, let segs = plan.chosenJourney?.walkSegments ?? plan.route?.segments {
            ForEach(Array(segs.enumerated()), id: \.offset) { _, s in
                if s.kind == "crossing", s.coordinates.count > 0, let kind = curbKind(s) {
                    CurbMarker(kind: kind)
                        .position(controller.point(for: s.coordinates[s.coordinates.count / 2]))
                        .allowsHitTesting(false)
                }
            }
        }
    }

    /// The steepest stretches, labeled on the line itself: "↑6%" climbing, "↓7%" descending, in travel order.
    /// Amber within your limits, ink over them. Spaced out on screen so they never pile up.
    @ViewBuilder private var hillChips: some View {
        if plan.mode == .route, let segs = plan.chosenJourney?.walkSegments ?? plan.route?.segments {
            ForEach(Array(hillPicks(segs).enumerated()), id: \.offset) { _, pick in
                HillChip(grade: pick.grade, over: pick.over).position(pick.at).allowsHitTesting(false)
            }
        }
    }

    private func hillPicks(_ segs: [Segment]) -> [(at: CGPoint, grade: Double, over: Bool)] {
        let candidates = segs
            .filter { $0.kind != "crossing" && abs($0.grade) >= 3 && $0.lengthM >= 20 && $0.coordinates.count > 1 }
            .sorted { abs($0.grade) > abs($1.grade) }
        var picks: [(at: CGPoint, grade: Double, over: Bool)] = []
        for s in candidates {
            let p = controller.point(for: s.coordinates[s.coordinates.count / 2])
            if picks.contains(where: { hypot($0.at.x - p.x, $0.at.y - p.y) < 64 }) { continue }
            picks.append((p, s.grade, s.slope == .over))
            if picks.count == 8 { break }
        }
        return picks
    }

    private func curbKind(_ s: Segment) -> CurbMarker.Kind? {
        if s.curb == "barrier" { return .barrier }
        if s.rampIssue == true { return .poorRamp }
        if s.curb == "unknown" { return .unknown }
        return nil
    }

    @ViewBuilder private var gapPin: some View {
        if plan.mode == .route, plan.chosenJourney == nil, let route = plan.route, !route.reachesDestination,
           let last = route.segments.last?.coordinates.last,
           Geo.dist(last, [plan.origin.point.lon, plan.origin.point.lat]) > 40 {   // on top of A it just hides A
            MovingPresetIcon(preset: plan.preset, size: 16, active: false)
                .foregroundStyle(Color.risoInk)
                .frame(width: 30, height: 30)
                .background(Color.risoPaper)
                .overlay(Rectangle().stroke(Color.risoInk, lineWidth: 2.5))
                .background(Rectangle().fill(Color.risoInk).offset(x: 3, y: 3))
                .position(controller.point(for: last))
                .allowsHitTesting(false)
                .accessibilityLabel("The closest point within your limits")
        }
    }

    @ViewBuilder
    private func stationMarks(near badge: CGPoint) -> some View {
        if plan.mode == .reach {
            ForEach(plan.stations) { s in
                let p = controller.point(for: s.station.point)
                let lit = plan.highlightStation == s.id
                let near = plan.ringDrag != nil && hypot(p.x - badge.x, p.y - badge.y) < 110
                StationDot(station: s, lit: lit, showName: lit || near)
                    .position(p)
            }
        }
    }

    @ViewBuilder
    private func pin(_ which: Plan.Which) -> some View {
        let place = which == .origin ? plan.origin : plan.destination
        LetterPin(letter: which == .origin ? "A" : "B", size: 30, big: true)
            .modifier(TourPin(on: which == .origin))
            .position(controller.point(for: place.point))
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("map"))
                .onChanged { v in plan.drag(which, to: controller.coordinate(at: v.location)) }
                .onEnded { v in plan.endDrag(which, at: controller.coordinate(at: v.location)) })
            .accessibilityElement()
            .accessibilityLabel(which == .origin ? "Start, A, \(place.name)" : "Destination, B, \(place.name)")
            .accessibilityHint("Change it in the trip card at the top")
    }
}

/// A station inside the reach ring: a small paper token when out of reach,
/// stamped in ink (with a little pop) the moment you can get there.
private struct StationDot: View {
    let station: ReachStation
    let lit: Bool
    let showName: Bool
    @State private var pop = false
    @State private var halo = false

    var body: some View {
        let on = station.reached || lit
        ZStack {
            if lit {
                Circle().stroke(Color.brand, lineWidth: 2.5)
                    .frame(width: 26, height: 26)
                    .scaleEffect(halo ? 1.7 : 0.7)
                    .opacity(halo ? 0 : 1)
                    .onAppear { withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { halo = true } }
                    .onDisappear { halo = false }
            }
            Image(systemName: "tram.fill")
                .font(.system(size: on ? 8 : 7, weight: .bold))
                .foregroundStyle(on ? Color.risoPaper : Color.risoInk)
                .frame(width: on ? 18 : 15, height: on ? 18 : 15)
                .background(lit ? Color.brand : on ? Color.risoInk : Color.risoPaper, in: Circle())
                .overlay(Circle().stroke(on ? Color.risoPaper : Color.risoInk, lineWidth: on ? 1.5 : 1.5))
                .background(Circle().fill(Color.risoInk).padding(on ? -1.5 : 0))
                .scaleEffect(pop ? 1.6 : 1)
            if showName {
                Text("\(station.station.name.uppercased())\(station.minutes.map { " · \($0) MIN" } ?? "")")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(Color.risoInk)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(Color.risoPaper.opacity(0.94))
                    .fixedSize()
                    .offset(x: 14)
                    .frame(width: 0, alignment: .leading)
            }
        }
        .allowsHitTesting(false)
        .animation(.snappy(duration: 0.2), value: lit)
        .animation(.snappy(duration: 0.2), value: station.reached)
        .onChange(of: station.reached) { _, now in
            guard now else { return }
            pop = true
            withAnimation(.spring(duration: 0.3, bounce: 0.5).delay(0.05)) { pop = false }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(station.reached ? "\(station.station.name), \(station.minutes ?? 0) minutes away" : "\(station.station.name), out of reach")
    }
}

/// The tour points at pin A.
private struct TourPin: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.tourTarget(.pin) } else { content }
    }
}

/// A stop on the map: a bus or a train in a small square. Blue when its card is open,
/// faded and struck through when your profile can't board there.
private struct StopMark: View {
    let rail: Bool
    let usable: Bool
    let lit: Bool
    var alert = false       // Muni says this stop is moved or closed
    var elevator: Plan.ElevatorFlag? = nil

    var body: some View {
        mark.overlay(alignment: .topLeading) {
            if let elevator { ElevatorBadge(closed: elevator == .closed).offset(x: -7, y: -7) }
        }
        .overlay(alignment: .topTrailing) {
            if alert {
                Text("!").font(.evenFixed(9, .heavy)).foregroundStyle(Color.ink)
                    .frame(width: 11, height: 11).background(Color.sun)
                    .overlay(Rectangle().stroke(Color.ink, lineWidth: 1))
                    .offset(x: 6, y: -6)
            }
        }
    }

    private var mark: some View {
        Image(systemName: rail ? "tram.fill" : "bus.fill")
            .font(.system(size: lit ? 10 : 8, weight: .bold))
            .foregroundStyle(lit ? Color.white : Color.risoInk)
            .frame(width: lit ? 22 : 16, height: lit ? 22 : 16)
            .background(lit ? Color.brand : Color.risoPaper)
            .overlay(Rectangle().stroke(Color.risoInk, lineWidth: 1.5))
            .overlay {
                if !usable && !lit {
                    Path { p in p.move(to: .init(x: 0, y: 16)); p.addLine(to: .init(x: 16, y: 0)) }
                        .stroke(Color.risoInk, lineWidth: 1.5)
                }
            }
            .background(Rectangle().fill(Color.risoInk).offset(x: 2, y: 2))
            .opacity(usable || lit ? 1 : 0.55)
            .animation(.snappy(duration: 0.2), value: lit)
    }
}

/// A hill's grade on the line: which way and how steep, "↑6%".
private struct HillChip: View {
    let grade: Double
    let over: Bool

    var body: some View {
        HStack(spacing: 1) {
            Image(systemName: grade > 0 ? "arrow.up" : "arrow.down").font(.system(size: 9, weight: .black))
            Text("\(Int(abs(grade).rounded()))%").font(.evenFixed(11, .heavy)).monospacedDigit()
        }
        .foregroundStyle(over ? Color.white : Color.risoInk)
        .padding(.horizontal, 5).frame(height: 20)
        .background(over ? Color.risoInk : Color(hex: 0xE0A100), in: Capsule())
        .overlay(Capsule().stroke(Color.risoPaper, lineWidth: 2))
        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
        .accessibilityLabel("\(grade > 0 ? "Uphill" : "Downhill") \(Int(abs(grade).rounded())) percent")
    }
}
