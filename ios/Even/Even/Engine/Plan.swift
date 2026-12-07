import CoreLocation
import Foundation
import Observation

/// Everything the screen shows, and every way to change it. Routes and reach are computed right here
/// on the phone, so they update as you move a pin.
@Observable
final class Plan {
    enum Mode: String { case route, reach }
    enum Which: String, Identifiable { case origin, destination; var id: String { rawValue } }

    static let reachMin = 2, reachMax = 30

    // data
    private(set) var router: Router?
    private(set) var loadError: String?

    // the question
    private(set) var origin: Place
    private(set) var destination: Place
    private(set) var preset: Preset
    private(set) var mode: Mode
    private(set) var minutes: Int

    // the answer
    private(set) var response: RouteResponse?
    private(set) var routeError: String?
    private(set) var reach: ReachResult?
    private(set) var stations: [ReachStation] = []
    private(set) var transit: [TransitJourney] = []   // bus and BART options, when they beat walking
    private(set) var chosen: Int?                       // which of them is on the map, nil = the walking route
    var chosenJourney: TransitJourney? { chosen.flatMap { $0 < transit.count ? transit[$0] : nil } }
    /// When A sits on a hill you can't get off: the nearest spot a full route to B starts from.
    private(set) var betterStart: (point: GeoPoint, meters: Double)?
    private(set) var transitData: TransitData?
    // live BART elevators
    private(set) var elevators: ElevatorStatus.Snapshot?
    private(set) var elevatorCheckFailed = false
    // live Muni Metro elevators (SFMTA's status page)
    private(set) var muniElevators: MuniElevators.Snapshot?
    private(set) var muniCheckFailed = false
    private var closedStops: Set<Int> = []
    private var elevatorTask: Task<Void, Never>?

    // around the map
    private(set) var tapped: GeoPoint?
    private(set) var inspected: InspectResponse?
    private(set) var stop: StopInfo?      // a tapped bus stop or station
    private(set) var blueZones: BlueZones?
    private(set) var parking: ParkingInfo?   // an open blue zone, and the others near B
    private(set) var live: Live = .off     // its live arrivals
    private var liveTask: Task<Void, Never>?
    private(set) var alerts: StopAlerts.Snapshot?   // Muni stop alerts, all of them
    private var alertTask: Task<Void, Never>?
    enum Live { case off, loading, loaded(Arrivals.Snapshot), failed }
    var hover: [Double]?                  // a point on the route, from the chart or a step
    var highlightStation: String?         // lit up on the map
    private(set) var fitToken = 0         // bump to fit the map to the ring
    private(set) var revision = 0         // bumps whenever what the map draws changes
    private(set) var flyTo: (point: [Double], n: Int)?
    var ringDrag: (angle: Double, meters: Double)?

    // going back: each of A and B remembers where it was
    private(set) var trail: [Which: [Place]] = [.origin: [], .destination: []]
    private var dragStart: [Which: Place] = [:]

    private let defaults = UserDefaults.standard

    init() {
        origin = Places.civicCenter
        // a start picked during onboarding, used once
        if defaults.object(forKey: "startLat") != nil {
            origin = Place(name: "My location", point: .init(lat: defaults.double(forKey: "startLat"), lon: defaults.double(forKey: "startLon")))
            defaults.removeObject(forKey: "startLat"); defaults.removeObject(forKey: "startLon")
        }
        destination = Places.suggestions[1]
        preset = Preset(rawValue: defaults.string(forKey: "preset") ?? "") ?? .manualWheelchair
        mode = Mode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .route
        let saved = defaults.integer(forKey: "minutes")
        minutes = (Plan.reachMin...Plan.reachMax).contains(saved) ? saved : 10
    }

    var profile: Profile { preset.profile }
    var route: Route? { response?.routes.first { $0.kind == .fitsProfile } }

    // MARK: loading

    func load() {
        guard router == nil else { return }
        do {
            router = Router(try SidewalkGraph.loadBundled())
            transitData = TransitData.loadBundled()
            blueZones = BlueZones.loadBundled()
            recompute()
            refreshElevators()
            refreshAlerts()
            refit()
        } catch {
            loadError = error.localizedDescription
        }
    }

    // MARK: changing the question

    func setPreset(_ p: Preset) {
        preset = p
        defaults.set(p.rawValue, forKey: "preset")
        recompute()
        refreshInspect()
        refreshStop()
        refreshParking()
        refit()
    }

    func setMode(_ m: Mode) {
        mode = m
        defaults.set(m.rawValue, forKey: "mode")
        tapped = nil; inspected = nil; stop = nil; parking = nil
        recompute()
        refit()
    }

    func setMinutes(_ m: Int) {
        let clamped = max(Plan.reachMin, min(Plan.reachMax, m))
        guard clamped != minutes else { return }
        minutes = clamped
        defaults.set(clamped, forKey: "minutes")
        recomputeReach()
    }

    /// Move A or B somewhere new, remembering where it was so it can go back.
    func move(_ which: Which, to place: Place, record: Bool = true) {
        let before = which == .origin ? origin : destination
        if record && !samePoint(before, place) { remember(which, before) }
        set(which, place)
        tapped = nil; inspected = nil; stop = nil; parking = nil
        recompute()
        refit()
        nameIfNeeded(which, place)
    }

    func swap() {
        remember(.origin, origin)
        remember(.destination, destination)
        (origin, destination) = (destination, origin)
        recompute()
    }

    func goBack(_ which: Which) {
        guard let prev = trail[which]?.popLast() else { return }
        set(which, prev)
        tapped = nil; inspected = nil
        recompute()
        refit()
    }

    func backTo(_ which: Which) -> String? { trail[which]?.last?.name }

    // dragging a pin re-plans live; the move is remembered once, when it's let go
    func drag(_ which: Which, to point: GeoPoint) {
        if dragStart[which] == nil { dragStart[which] = which == .origin ? origin : destination }
        set(which, Place(name: "Dropped pin", point: point))
        recompute()
    }

    func endDrag(_ which: Which, at point: GeoPoint) {
        let place = Place(name: "Dropped pin", point: point)
        if let start = dragStart.removeValue(forKey: which), !samePoint(start, place) { remember(which, start) }
        set(which, place)
        recompute()
        nameIfNeeded(which, place)
    }

    // MARK: the map

    func tap(_ point: GeoPoint) {
        tapped = point
        stop = nil; parking = nil
        refreshInspect()
    }

    // MARK: stops

    func openStop(_ mark: TransitData.Mark) {
        tapped = nil; inspected = nil; parking = nil
        stop = StopInfo(mark: mark, name: "", kind: "", slope: 0, boarding: .ok, departures: [], crossings: [])
        refreshStop()
        watchArrivals(mark)
        refreshAlerts()
    }

    func closeStop() { stop = nil; revision += 1 }

    // MARK: parking

    /// Where parking times are to: B on a route, A in Reach (the place you'd leave from).
    var parkingTarget: Place { mode == .route ? destination : origin }

    static let parkingNearM = 600.0      // the "nearby" options: about three blocks
    static let parkingOptions = 4

    /// The blue zone closest to B, with the next few, as the parking layer turns on.
    func showNearestParking() {
        guard let first = blueZones?.near(parkingTarget.point, within: Plan.parkingNearM).first else { parking = nil; revision += 1; return }
        openParking(first.spot)
    }

    func openParking(_ spot: BlueZones.Spot) {
        tapped = nil; inspected = nil; stop = nil
        parking = ParkingInfo(spot: spot, target: parkingTarget.name, options: [])
        refreshParking()
        fly(to: [spot.lon, spot.lat])
    }

    func closeParking() { parking = nil; revision += 1 }

    /// Each option's time to the target within your limits, from one backward search.
    private func refreshParking() {
        defer { revision += 1 }
        guard let open = parking?.spot, let zones = blueZones, let router else { parking = nil; return }
        let target = parkingTarget
        let back = try? router.walkTimes(target.point, profile: profile, limit: 3600, toward: true)
        var spots = zones.near(target.point, within: Plan.parkingNearM).prefix(Plan.parkingOptions).map(\.spot)
        spots.removeAll { $0.id == open.id }
        let options = ([open] + spots.prefix(Plan.parkingOptions - 1)).map { s in
            ParkingInfo.Option(spot: s,
                               seconds: back.flatMap { router.timeNear(s.point, $0.time) },
                               curbGrade: router.inspect(s.point, profile: profile).grade)
        }
        let others = options.dropFirst().sorted { ($0.seconds ?? .infinity) < ($1.seconds ?? .infinity) }
        parking = ParkingInfo(spot: open, target: target.name, options: [options[0]] + others)
    }

    /// Park here: the blue zone becomes A, and the route goes on from it.
    func startFromParking() {
        guard let s = parking?.spot else { return }
        if mode != .route { setMode(.route) }
        move(.origin, to: Place(name: s.title, point: s.point))
    }

    /// Muni's stop alerts, at most every 5 minutes (one request covers every stop).
    func refreshAlerts() {
        if let a = alerts, Date.now.timeIntervalSince(a.checked) < StopAlerts.minAge { return }
        guard alertTask == nil, Secrets.key511 != nil else { return }
        alertTask = Task {
            defer { alertTask = nil }
            if let snap = try? await StopAlerts.fetch() { alerts = snap; revision += 1 }
        }
    }

    /// Alerts naming any of this mark's stops. `local` drops system-wide notices that name hundreds.
    func alerts(for m: TransitData.Mark, local: Bool = false) -> [StopAlerts.Alert] {
        guard let a = alerts, let t = transitData else { return [] }
        let codes = Set(m.stops.compactMap { t.stopCode[$0] })
        guard !codes.isEmpty else { return [] }
        return a.alerts.filter { !$0.stops.isDisjoint(with: codes) && (!local || $0.stops.count <= 10) }
            .sorted { $0.stops.count < $1.stops.count }      // the ones about this stop first
    }

    /// Live times for the open stop, every 2 minutes while its card stays open (the 511 key allows 60 an hour).
    private func watchArrivals(_ mark: TransitData.Mark) {
        liveTask?.cancel()
        guard let code = transitData?.stopCode[mark.id], Secrets.key511 != nil else { live = .off; return }
        live = .loading
        liveTask = Task {
            while !Task.isCancelled, stop?.mark.id == mark.id {
                do { live = .loaded(try await Arrivals.fetch(code)) } catch { if case .loading = live { live = .failed } }
                try? await Task.sleep(for: .seconds(120))
            }
        }
    }

    /// Can this profile get on anything at this mark right now? Faded on the map when not.
    func canBoard(_ m: TransitData.Mark) -> Bool {
        guard let t = transitData else { return true }
        let p = profile
        return m.stops.contains { s in t.stopRoutes[s].contains { t.boarding(s, t.lines[$0], p, closed: closedStops) == .ok } }
    }

    /// The open stop again: what leaves next, who can board, and the crosswalks around it.
    private func refreshStop() {
        defer { revision += 1 }
        guard let mark = stop?.mark, let t = transitData, let router else { stop = nil; return }
        let p = profile
        let rows = t.departures(mark.stops, at: .now).map { d in
            StopInfo.Row(departure: d, boarding: t.boarding(d.stop, d.line, p, closed: closedStops))
        }
        let first = mark.stops[0]
        let types = Set(mark.stops.flatMap { t.stopRoutes[$0] }.map { t.lines[$0].type })
        let kind = t.stopAgency[first] == 1 ? "BART station"
            : types.contains(where: { $0 != 3 }) ? (types.contains(3) ? "Muni stop" : "Muni Metro stop")
            : "Bus stop"
        stop = StopInfo(mark: mark, name: t.stopName[first], kind: kind, slope: t.stopSlope[first],
                        boarding: rows.map(\.boarding).min() ?? .ok, departures: rows,
                        crossings: router.crossings(near: mark.point))
    }

    func closeInspect() { tapped = nil; inspected = nil; revision += 1 }

    /// The tapped spot becomes A or B: named by its street now, by its address once it arrives.
    func useTapped(as which: Which) {
        guard let point = tapped else { return }
        let name = inspected?.found == true ? (inspected?.name ?? "Dropped pin") : "Dropped pin"
        move(which, to: Place(name: name, point: point))
    }

    func routeTo(_ station: RailStation) {
        move(.destination, to: Place(name: station.name, point: station.point))
        setMode(.route)
    }

    func refit() { fitToken += 1 }

    func fly(to point: [Double]) { flyTo = (point, (flyTo?.n ?? 0) + 1) }

    // MARK: internals

    private func set(_ which: Which, _ place: Place) {
        if which == .origin { origin = place } else { destination = place }
    }

    private func remember(_ which: Which, _ place: Place) {
        var list = (trail[which] ?? []).filter { !samePoint($0, place) }
        list.append(place)
        trail[which] = Array(list.suffix(10))
    }

    private func samePoint(_ a: Place, _ b: Place) -> Bool {
        abs(a.point.lat - b.point.lat) < 1e-6 && abs(a.point.lon - b.point.lon) < 1e-6
    }

    private func nameIfNeeded(_ which: Which, _ place: Place) {
        guard place.name == "Dropped pin" else { return }
        Task {
            let name = await PinNamer.name(for: place.point)
            guard name != "Dropped pin" else { return }
            let current = which == .origin ? origin : destination
            if samePoint(current, place) { set(which, Place(name: name, point: place.point)) }
        }
    }

    private func refreshInspect() {
        defer { revision += 1 }
        guard let router, let tapped else { inspected = nil; return }
        inspected = router.inspect(tapped, profile: profile)
    }

    private func recompute() {
        guard let router else { return }
        do {
            response = try router.plan(from: origin.point, to: destination.point, profile: profile)
            routeError = nil
        } catch {
            response = nil
            routeError = error.localizedDescription
        }
        recomputeTransit()
        recomputeBetterStart()
        recomputeReach()
    }

    /// Transit options, kept only when they help: walking can't get there, or the ride saves 5+ minutes.
    /// Skipped while a pin is being dragged, it's too much work for every frame.
    private func recomputeTransit() {
        guard mode == .route, dragStart.isEmpty, let router, let transitData, response != nil else {
            if dragStart.isEmpty { transit = [] }
            return
        }
        refreshElevators()      // no-op unless the last check is over 5 minutes old
        let options = TransitPlanner(data: transitData, router: router, closed: closedStops)
            .journeys(from: origin.point, to: destination.point, profile: profile)
        let walk = route
        let walkMin = walk.map { $0.summary.durationS / 60 } ?? .infinity
        transit = options.filter { walk?.reachesDestination != true || Double($0.minutes) + 5 <= walkMin }
        chosen = nil      // new options, back to the walking route
    }

    /// A is "boxed in" when the route gives up within a few dozen meters: every way off the spot is too steep.
    /// Search backward from B to everywhere that can reach it, and offer the closest of those to A.
    private func recomputeBetterStart() {
        betterStart = nil
        guard mode == .route, dragStart.isEmpty, transit.isEmpty, let router, let r = route,
              !r.reachesDestination, r.summary.distanceM < 80,
              let back = try? router.walkTimes(destination.point, profile: profile, limit: 4 * 3600, toward: true),
              let near = router.nearestReached(to: origin.point, back.time), near.meters > 15 else { return }
        betterStart = near
    }

    func useBetterStart() {
        guard let b = betterStart else { return }
        move(.origin, to: Place(name: "Dropped pin", point: b.point))
    }

    /// Ask BART and SFMTA which elevators are out, at most every 5 minutes. A BART station with one out,
    /// or a Muni Metro station SFMTA calls not accessible, drops out of trip planning until it's back,
    /// and the options are planned again. A failed check keeps the last answer.
    func refreshElevators() {
        if let e = elevators, Date.now.timeIntervalSince(e.checked) < 300,
           let m = muniElevators, Date.now.timeIntervalSince(m.checked) < 300 { return }
        guard elevatorTask == nil else { return }
        elevatorTask = Task {
            defer { elevatorTask = nil }
            async let bart = try? ElevatorStatus.fetch()
            async let muni = try? MuniElevators.fetch()
            let (b, m) = await (bart, muni)
            if let b { elevators = b }
            elevatorCheckFailed = b == nil
            if let m { muniElevators = m }
            muniCheckFailed = m == nil
            guard let t = transitData else { return }
            let closed = t.closedStops(elevators?.outages ?? [])
                .union(t.closedMuniStops((muniElevators?.stations ?? []).filter { !$0.accessible }))
            if closed != closedStops {
                closedStops = closed
                recomputeTransit()
                refreshStop()
            }
            revision += 1
        }
    }

    /// Muni Metro elevators out at a stop's station, when the station itself is still open:
    /// "Hallidie Plaza - Street Elevator". Use another entrance.
    func elevatorsOut(at m: TransitData.Mark) -> [String] {
        guard let t = transitData, t.stopAgency[m.id] == 0 else { return [] }
        return elevatorsOut(named: t.stopName[m.id])
    }

    /// The same, by a Muni stop's name: "Metro Powell Station/Outbound".
    func elevatorsOut(named name: String) -> [String] {
        (muniElevators?.stations ?? [])
            .filter { name.contains("\(MuniElevators.key($0.name))") && name.contains("Station") }
            .flatMap(\.out)
    }

    enum ElevatorFlag { case closed, partial }

    /// For a stop's mark: closed (an outage keeps you off), partial (one out, the station still works), or fine.
    func elevatorFlag(_ m: TransitData.Mark) -> ElevatorFlag? {
        if m.stops.contains(where: closedStops.contains) { return .closed }
        return elevatorsOut(at: m).isEmpty ? nil : .partial
    }

    /// Elevators out at the stations a trip gets on or off at, still open: "Powell: Hallidie Plaza - Street Elevator".
    func elevatorWarnings(_ j: TransitJourney) -> [String] {
        var out: [String] = []
        for leg in j.legs {
            guard case let .ride(_, _, board, alight, _, _, _, _, _) = leg else { continue }
            for name in [board, alight] {
                let list = elevatorsOut(named: name)
                guard !list.isEmpty else { continue }
                let line = "\(MuniElevators.key(name.replacingOccurrences(of: "Metro ", with: ""))): \(list.joined(separator: ", "))"
                if !out.contains(line) { out.append(line) }
            }
        }
        return out
    }

    /// Stations Even is steering around: BART in San Francisco only (the feed covers the whole system),
    /// and Muni Metro stations SFMTA calls not accessible. "Powell Street · Street - Hallidie Plaza".
    var elevatorLines: [String] {
        guard let t = transitData else { return [] }
        let bart = (elevators?.outages ?? [])
            .filter { o in t.stopStation.indices.contains { t.stopAgency[$0] == 1 && t.stopStation[$0] == o.station } }
            .map { "BART \(t.stationName($0.station)) · \($0.elevator)" }
        let muni = (muniElevators?.stations ?? []).filter { !$0.accessible }
            .map { "Muni \($0.name)" + ($0.out.isEmpty ? "" : " · " + $0.out.joined(separator: ", ")) }
        return bart + muni
    }

    /// Show a transit option on the map (nil: back to the walking route).
    func choose(_ i: Int?) {
        chosen = i
        revision += 1
        refit()
    }

    private func recomputeReach() {
        defer { revision += 1 }
        guard let router, mode == .reach else { reach = nil; stations = []; return }
        guard let r = try? router.reach(from: origin.point, profile: profile, seconds: Double(minutes * 60)) else {
            reach = nil; stations = []; return
        }
        reach = r
        stations = RailStation.all
            .filter { Geo.dist([r.origin.lon, r.origin.lat], [$0.point.lon, $0.point.lat]) <= r.radiusM }
            .map { s in
                let t = router.timeTo(r, s.point)
                return ReachStation(station: s, minutes: t.map { max(1, Int(($0 / 60).rounded())) })
            }
    }
}

/// A tapped stop, as its card shows it.
struct StopInfo {
    struct Row {
        let departure: TransitData.Departure
        let boarding: TransitData.Boarding
    }
    let mark: TransitData.Mark
    let name: String
    let kind: String                         // "Bus stop", "Muni Metro stop", "BART station"
    let slope: Double                        // steepest sidewalk where you wait
    let boarding: TransitData.Boarding       // the best of its lines
    let departures: [Row]
    let crossings: [(point: [Double], curb: Router.CurbState)]
}
