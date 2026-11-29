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

    // around the map
    private(set) var tapped: GeoPoint?
    private(set) var inspected: InspectResponse?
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
            recompute()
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
        refit()
    }

    func setMode(_ m: Mode) {
        mode = m
        defaults.set(m.rawValue, forKey: "mode")
        tapped = nil; inspected = nil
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
        tapped = nil; inspected = nil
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
        refreshInspect()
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
        recomputeReach()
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
