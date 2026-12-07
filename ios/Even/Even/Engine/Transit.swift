import Foundation

/// Muni and BART schedules from pipeline/build_transit.py, bundled so trips plan offline.
/// Muni data reproduced with permission granted by the City and County of San Francisco.
final class TransitData {
    private struct File: Decodable {
        struct Stops: Decodable {
            let name: [String], lat: [Double], lon: [Double], node: [Int], slope: [Double]
            let agency: [Int], station: [String?], rail_ok: [Bool]
            let code: [String?]?        // 511 stopcode, missing in older files
        }
        struct Routes: Decodable {
            let short: [String], long: [String], type: [Int], agency: [Int], color: [String], text: [String]
        }
        struct Pattern: Decodable {
            let route: Int, headsign: String, stops: [Int], offsets: [Int]
            let weekday: [Int], saturday: [Int], sunday: [Int]
            let shape: Int?, cuts: [Int]?           // missing in files from before shapes
        }
        struct Shapes: Decodable { let n: [Int], g: [Int] }
        let stops: Stops
        let routes: Routes
        let patterns: [Pattern]
        let shapes: Shapes?
    }

    struct Line { let short: String, long: String, type: Int, agency: Int, color: String, text: String }
    struct Pattern {
        let route: Int, headsign: String, stops: [Int], offsets: [Int]
        let starts: [String: [Int]]       // day -> first-stop departures, seconds after midnight, sorted
        let shape: Int                    // index into shapes, -1 for none
        let cuts: [Int]                   // per stop: the shape segment it sits on
    }
    /// The streets each pattern runs along, [lon, lat] points.
    let shapes: [[[Double]]]

    /// A ride from one stop of a pattern to a later one, along the streets when the shape is known.
    func ridePath(_ pi: Int, from a: Int, to b: Int) -> [[Double]] {
        let pat = patterns[pi]
        let ends = [pat.stops[a], pat.stops[b]].map { [stopPoint[$0].lon, stopPoint[$0].lat] }
        guard pat.shape >= 0, pat.cuts.count == pat.stops.count else {
            return pat.stops[a...b].map { [stopPoint[$0].lon, stopPoint[$0].lat] }
        }
        let sh = shapes[pat.shape], lo = pat.cuts[a] + 1, hi = pat.cuts[b]
        return [ends[0]] + (lo <= hi ? Array(sh[lo...hi]) : []) + [ends[1]]
    }

    let stopName: [String], stopNode: [Int], stopSlope: [Double], stopAgency: [Int]
    let stopStation: [String?], stopRailOK: [Bool], stopPoint: [GeoPoint]
    let stopCode: [String?]
    let lines: [Line]
    let patterns: [Pattern]
    /// stop -> every (pattern, position) that calls there
    let callsAt: [[(pattern: Int, pos: Int)]]
    /// stop -> the lines that call there
    let stopRoutes: [[Int]]

    /// One mark on the map per bus stop, one per BART station (its platforms share it).
    struct Mark: Identifiable {
        let id: Int
        let point: GeoPoint
        let stops: [Int]
        let rail: Bool          // a train stops here, not only buses
    }
    let marks: [Mark]

    static let steepStop = 8.33            // a bus ramp onto a sidewalk steeper than ADA's ramp limit

    /// Why someone can or can't get on, best first.
    enum Boarding: Int, Comparable {
        case ok, steep, platform, closed
        static func < (a: Boarding, b: Boarding) -> Bool { a.rawValue < b.rawValue }
    }

    /// Can this profile get on this line here? The planner and the stop card both ask this.
    func boarding(_ stop: Int, _ line: Line, _ p: Profile, closed: Set<Int>) -> Boarding {
        if closed.contains(stop) { return .closed }                 // elevator out: no way down or up
        if line.agency == 1 { return .ok }                          // BART: every station has elevators
        if line.type == 3 { return p.requireRamps && stopSlope[stop] > TransitData.steepStop ? .steep : .ok }
        return stopRailOK[stop] ? .ok : .platform                   // Muni Metro / F: accessible platforms only
    }

    /// One line and direction leaving a stop, and its next scheduled times.
    struct Departure {
        let line: Line
        let headsign: String
        let stop: Int           // the stop (or platform) it leaves from
        let next: [Int]         // seconds after midnight
    }

    /// What leaves these stops next, by line and direction. BART is grouped by direction only,
    /// since several of its lines share each platform.
    func departures(_ stops: [Int], at date: Date, count: Int = 2) -> [Departure] {
        let day = TransitData.dayKey(date), now = TransitData.secondsOfDay(date)
        var groups: [String: (route: Int, headsign: String, stop: Int, times: [Int])] = [:]
        for s in stops {
            for c in callsAt[s] {
                let p = patterns[c.pattern]
                guard c.pos < p.stops.count - 1 else { continue }     // end of the line: no one boards
                let key = lines[p.route].agency == 1 ? "bart|\(p.headsign)" : "\(p.route)|\(p.headsign)"
                var g = groups[key] ?? (route: p.route, headsign: p.headsign, stop: s, times: [])
                if let starts = p.starts[day], let i = TransitData.firstIndex(starts, atLeast: now - p.offsets[c.pos]) {
                    g.times += starts[i..<min(starts.count, i + count)].map { $0 + p.offsets[c.pos] }
                }
                groups[key] = g
            }
        }
        return groups.values
            .map { Departure(line: lines[$0.route], headsign: $0.headsign, stop: $0.stop, next: Array($0.times.sorted().prefix(count))) }
            .sorted { a, b in
                let order = a.line.short.localizedStandardCompare(b.line.short)
                return order == .orderedSame ? a.headsign < b.headsign : order == .orderedAscending
            }
    }

    static func dayKey(_ date: Date) -> String {
        switch Calendar.current.component(.weekday, from: date) {
        case 1: "sunday"
        case 7: "saturday"
        default: "weekday"
        }
    }

    static func secondsOfDay(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        return (c.hour ?? 0) * 3600 + (c.minute ?? 0) * 60 + (c.second ?? 0)
    }

    /// First index in a sorted list at or after x.
    static func firstIndex(_ a: [Int], atLeast x: Int) -> Int? {
        var lo = 0, hi = a.count
        while lo < hi { let mid = (lo + hi) / 2; if a[mid] < x { lo = mid + 1 } else { hi = mid } }
        return lo < a.count ? lo : nil
    }

    /// Stops you can't use while these elevators are out: every platform of that BART station, and the
    /// Muni Metro station underneath when it's a street elevator the two share.
    func closedStops(_ outages: [ElevatorStatus.Outage]) -> Set<Int> {
        var out = Set<Int>()
        for o in outages {
            for i in stopName.indices where stopAgency[i] == 1 && stopStation[i] == o.station { out.insert(i) }
            if o.street, let shared = ElevatorStatus.sharedWithMuni[o.station] {
                for i in stopName.indices where stopAgency[i] == 0 && stopName[i].contains("\(shared) Station") { out.insert(i) }
            }
        }
        return out
    }

    /// Muni Metro stops at stations SFMTA says aren't accessible right now: "Powell Station" closes
    /// "Metro Powell Station/Downtown" and "/Outbound".
    func closedMuniStops(_ stations: [MuniElevators.Station]) -> Set<Int> {
        var out = Set<Int>()
        for st in stations {
            let key = MuniElevators.key(st.name)
            for i in stopName.indices where stopAgency[i] == 0 && stopName[i].contains(key) && stopName[i].contains("Station") {
                out.insert(i)
            }
        }
        return out
    }

    /// "Powell Street" for "POWL", from the schedule's own station names.
    func stationName(_ code: String) -> String {
        stopName.indices.first { stopAgency[$0] == 1 && stopStation[$0] == code }.map { stopName[$0] } ?? code
    }

    static func loadBundled() -> TransitData? {
        guard let url = Bundle.main.url(forResource: "transit-sf", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? TransitData(data: data)
    }

    init(data: Data) throws {
        let f = try JSONDecoder().decode(File.self, from: data)
        let s = f.stops
        stopName = s.name; stopNode = s.node; stopSlope = s.slope; stopAgency = s.agency
        stopStation = s.station; stopRailOK = s.rail_ok
        stopCode = s.code ?? Array(repeating: nil, count: s.name.count)
        stopPoint = zip(s.lat, s.lon).map { GeoPoint(lat: $0, lon: $1) }
        let r = f.routes
        lines = r.short.indices.map { Line(short: r.short[$0], long: r.long[$0], type: r.type[$0], agency: r.agency[$0],
                                            color: r.color[$0], text: r.text[$0]) }
        patterns = f.patterns.map {
            Pattern(route: $0.route, headsign: $0.headsign, stops: $0.stops, offsets: $0.offsets,
                    starts: ["weekday": $0.weekday, "saturday": $0.saturday, "sunday": $0.sunday],
                    shape: $0.shape ?? -1, cuts: $0.cuts ?? [])
        }
        // shape points are delta encoded across the whole list, like the sidewalk graph
        var shp: [[[Double]]] = [], x = 0, y = 0, k = 0
        if let sh = f.shapes {
            for count in sh.n {
                var pts: [[Double]] = []
                pts.reserveCapacity(count)
                for _ in 0..<count {
                    x += sh.g[k]; y += sh.g[k + 1]; k += 2
                    pts.append([Double(x) / 1e6, Double(y) / 1e6])
                }
                shp.append(pts)
            }
        }
        shapes = shp
        var calls = Array(repeating: [(pattern: Int, pos: Int)](), count: s.name.count)
        for (pi, p) in patterns.enumerated() {
            for (pos, st) in p.stops.enumerated() { calls[st].append((pi, pos)) }
        }
        callsAt = calls
        // locals, so nothing below touches self before init is done
        let pats = patterns, ls = lines, pts = stopPoint
        let routes = calls.map { cs in Array(Set(cs.map { pats[$0.pattern].route })).sorted() }
        stopRoutes = routes

        // BART platforms fold into their station; every other stop is its own mark
        var out: [Mark] = [], station: [String: Int] = [:]
        for i in s.name.indices where !routes[i].isEmpty {
            let rail = routes[i].contains { ls[$0].type != 3 }
            if s.agency[i] == 1, let code = s.station[i] {
                if let k = station[code] {
                    let m = out[k]
                    out[k] = Mark(id: m.id, point: m.point, stops: m.stops + [i], rail: true)
                    continue
                }
                station[code] = out.count
            }
            out.append(Mark(id: i, point: pts[i], stops: [i], rail: rail))
        }
        marks = out
    }
}

/// One way to get there with transit.
struct TransitJourney: Identifiable {
    enum Leg {
        case walk(to: String, seconds: Double, route: Route?)
        case ride(line: TransitData.Line, headsign: String, board: String, alight: String,
                  departs: Int, arrives: Int, stops: Int, everyMin: Int?, path: [[Double]])
    }
    let id = UUID()
    let legs: [Leg]
    let departs: Int        // seconds after midnight, when you set off from A
    let arrives: Int        // at B
    var minutes: Int { max(1, Int((Double(arrives - departs) / 60).rounded())) }
    /// the walking parts, drawn like any route
    var walkSegments: [Segment] {
        legs.flatMap { if case let .walk(_, _, route) = $0 { return route?.segments ?? [] } else { return [] } }
    }
    var walkSteps: [Step] {
        legs.flatMap { if case let .walk(_, _, route) = $0 { return route?.steps ?? [] } else { return [] } }
    }
    /// the rides: path and line color
    var ridePaths: [(path: [[Double]], color: String)] {
        legs.compactMap { if case let .ride(line, _, _, _, _, _, _, _, path) = $0 { return (path, line.color) } else { return nil } }
    }
    /// rides BART somewhere, so its elevators matter for this trip
    var usesBART: Bool { rides.contains { $0.line.agency == 1 } }
    var allCoordinates: [[Double]] { walkSegments.flatMap(\.coordinates) + ridePaths.flatMap(\.path) }
    var rides: [(line: TransitData.Line, headsign: String)] {
        legs.compactMap { if case let .ride(line, headsign, _, _, _, _, _, _, _) = $0 { return (line, headsign) } else { return nil } }
    }
}

/// RAPTOR (Delling, Pajor, Werneck 2012) over the bundled schedules, with Even's own routing for every
/// walk: to the first stop, between stops, and from the last stop to B. You only board and get off
/// where your profile can: any bus stop (Muni buses kneel or have a ramp) unless the sidewalk there is
/// too steep for a ramp, accessible Muni Metro platforms, and BART stations (all have elevators).
@MainActor
struct TransitPlanner {
    let data: TransitData
    let router: Router
    var closed: Set<Int> = []              // stops behind an elevator that's out right now

    static let accessLimit = 20.0 * 60     // walk at most this long to the first stop, and from the last
    static let maxRides = 2                // one transfer
    static let boardBuffer = 60            // be at the stop a minute early
    static let transferM = 120.0           // stops this close count as a transfer on foot

    private func canUse(_ stop: Int, _ pattern: Int, _ p: Profile) -> Bool {
        data.boarding(stop, data.lines[data.patterns[pattern].route], p, closed: closed) == .ok
    }

    private enum Parent {
        case access
        case ride(pattern: Int, start: Int, boardStop: Int, boardPos: Int, alightPos: Int)
        case transfer(from: Int, seconds: Int)
    }

    /// Up to two options: the fastest with one ride, and with a transfer when that's clearly faster.
    func journeys(from a: GeoPoint, to b: GeoPoint, profile p: Profile, at date: Date = .now) -> [TransitJourney] {
        guard let access = try? router.walkTimes(a, profile: p, limit: TransitPlanner.accessLimit),
              let egress = try? router.walkTimes(b, profile: p, limit: TransitPlanner.accessLimit, toward: true)
        else { return [] }
        let day = TransitData.dayKey(date)
        let now = TransitData.secondsOfDay(date)
        let n = data.stopName.count
        let inf = Int.max / 4

        // round 0: walking to each stop
        var arrive = [[Int]](repeating: [Int](repeating: inf, count: n), count: TransitPlanner.maxRides + 1)
        var parent = [[Parent?]](repeating: [Parent?](repeating: nil, count: n), count: TransitPlanner.maxRides + 1)
        var marked = Set<Int>()
        for s in 0..<n {
            let t = access.time[data.stopNode[s]]
            if t.isFinite && t <= TransitPlanner.accessLimit {
                arrive[0][s] = now + Int(t)
                parent[0][s] = .access
                marked.insert(s)
            }
        }
        var best = arrive[0]

        for k in 1...TransitPlanner.maxRides {
            // the earliest marked stop on each pattern
            var queue: [Int: Int] = [:]
            for s in marked {
                for c in data.callsAt[s] where canUse(s, c.pattern, p) {
                    queue[c.pattern] = min(queue[c.pattern] ?? c.pos, c.pos)
                }
            }
            var improved = Set<Int>()
            for (pi, startPos) in queue {
                let pat = data.patterns[pi]
                guard let starts = pat.starts[day], !starts.isEmpty else { continue }
                var trip: Int? = nil, boardStop = -1, boardPos = -1
                for pos in startPos..<pat.stops.count {
                    let s = pat.stops[pos]
                    if let t = trip, canUse(s, pi, p) {
                        let arr = t + pat.offsets[pos]
                        if arr < best[s] {
                            arrive[k][s] = arr; best[s] = arr
                            parent[k][s] = .ride(pattern: pi, start: t, boardStop: boardStop, boardPos: boardPos, alightPos: pos)
                            improved.insert(s)
                        }
                    }
                    // can we be on an earlier trip from here?
                    let ready = arrive[k - 1][s]
                    if ready < inf, canUse(s, pi, p) {
                        let need = ready + TransitPlanner.boardBuffer - pat.offsets[pos]
                        if let i = firstIndex(starts, atLeast: need), trip == nil || starts[i] < trip! {
                            trip = starts[i]; boardStop = s; boardPos = pos
                        }
                    }
                }
            }
            // short transfers on foot: other platforms of the station, or a stop across the street
            if k < TransitPlanner.maxRides {
                for s in improved {
                    for o in nearbyStops(s) where o != s {
                        let secs = transferSeconds(s, o, p)
                        let arr = arrive[k][s] + secs
                        if arr < best[o] {
                            arrive[k][o] = arr; best[o] = arr
                            parent[k][o] = .transfer(from: s, seconds: secs)
                            improved.insert(o)
                        }
                    }
                }
            }
            marked = improved
            if marked.isEmpty { break }
        }

        // best arrival at B for each number of rides
        var options: [(k: Int, stop: Int, arrival: Int)] = []
        for k in 1...TransitPlanner.maxRides {
            var pick: (Int, Int)? = nil
            for s in 0..<n where arrive[k][s] < inf {
                guard case .ride = parent[k][s] else { continue }      // finish on a ride, then walk
                let t = egress.time[data.stopNode[s]]
                guard t.isFinite, t <= TransitPlanner.accessLimit else { continue }
                let total = arrive[k][s] + Int(t)
                if pick == nil || total < pick!.1 { pick = (s, total) }
            }
            if let (s, total) = pick { options.append((k, s, total)) }
        }
        // keep the transfer option only when it saves real time
        if options.count == 2, options[1].arrival > options[0].arrival - 5 * 60 { options.removeLast() }

        return options.compactMap { opt in
            // where the walks really start and end: the approach can begin at any sidewalk near A or B
            let firstStop = firstBoarding(opt.k, opt.stop, parent)
            let start = firstStop.map { router.point(ofNode: router.root(of: data.stopNode[$0], access.prev)) } ?? a
            let end = router.point(ofNode: router.root(of: data.stopNode[opt.stop], egress.prev))
            return build(opt.k, opt.stop, arrival: opt.arrival, parent: parent, arrive: arrive,
                         from: start, to: end, profile: p, day: day, now: now)
        }
    }

    // MARK: helpers

    /// The stop a journey first boards at, following its parents back to round 0.
    private func firstBoarding(_ k: Int, _ last: Int, _ parent: [[Parent?]]) -> Int? {
        var round = k, s = last
        while round > 0 {
            switch parent[round][s] {
            case let .transfer(from, _): s = from
            case let .ride(_, _, boardStop, _, _): s = boardStop; round -= 1
            default: return nil
            }
        }
        return s
    }

    private func firstIndex(_ a: [Int], atLeast x: Int) -> Int? { TransitData.firstIndex(a, atLeast: x) }

    private func nearbyStops(_ s: Int) -> [Int] {
        let here = data.stopPoint[s]
        return data.stopPoint.indices.filter { o in
            if let st = data.stopStation[s], st == data.stopStation[o] { return true }
            let q = data.stopPoint[o]
            if abs(q.lat - here.lat) > 0.0015 || abs(q.lon - here.lon) > 0.002 { return false }
            return Geo.dist([here.lon, here.lat], [q.lon, q.lat]) <= TransitPlanner.transferM
        }
    }

    /// Same station: two minutes for the elevators. A nearby stop: the walk, padded for crossing.
    private func transferSeconds(_ a: Int, _ b: Int, _ p: Profile) -> Int {
        if let st = data.stopStation[a], st == data.stopStation[b] { return 120 }
        let d = Geo.dist([data.stopPoint[a].lon, data.stopPoint[a].lat], [data.stopPoint[b].lon, data.stopPoint[b].lat])
        return Int(d * 1.4 / p.speedMps) + 60
    }

    private func walkRoute(_ from: GeoPoint, _ to: GeoPoint, _ p: Profile) -> Route? {
        (try? router.plan(from: from, to: to, profile: p))?.routes.first { $0.kind == .fitsProfile }
    }

    private func build(_ k: Int, _ last: Int, arrival: Int, parent: [[Parent?]], arrive: [[Int]],
                       from a: GeoPoint, to b: GeoPoint, profile p: Profile, day: String, now: Int) -> TransitJourney? {
        var legs: [TransitJourney.Leg] = []
        // the last walk, from the final stop to B
        let lastPoint = router.point(ofNode: data.stopNode[last])
        let egressRoute = walkRoute(lastPoint, b, p)
        legs.append(.walk(to: "your destination", seconds: Double(arrival - arrive[k][last]), route: egressRoute))

        var round = k, s = last
        while round > 0 {
            switch parent[round][s] {
            case let .transfer(from, secs):
                legs.append(.walk(to: data.stopName[s], seconds: Double(secs),
                                  route: walkRoute(router.point(ofNode: data.stopNode[from]), router.point(ofNode: data.stopNode[s]), p)))
                s = from
            case let .ride(pi, start, boardStop, boardPos, alightPos):
                let pat = data.patterns[pi]
                let departs = start + pat.offsets[boardPos]
                legs.append(.ride(line: data.lines[pat.route], headsign: pat.headsign,
                                  board: data.stopName[boardStop], alight: data.stopName[s],
                                  departs: departs, arrives: start + pat.offsets[alightPos],
                                  stops: alightPos - boardPos, everyMin: headway(pat, boardPos, day, departs),
                                  path: data.ridePath(pi, from: boardPos, to: alightPos)))
                s = boardStop
                round -= 1
            default:
                return nil
            }
        }
        guard case .access = parent[0][s] else { return nil }
        let firstPoint = router.point(ofNode: data.stopNode[s])
        legs.append(.walk(to: data.stopName[s], seconds: Double(arrive[0][s] - now), route: walkRoute(a, firstPoint, p)))
        legs.reverse()

        // leave just in time for the first ride, not right now
        var departs = now
        if case let .ride(_, _, _, _, rideDeparts, _, _, _, _) = legs[1], case let .walk(_, secs, _) = legs[0] {
            departs = rideDeparts - TransitPlanner.boardBuffer - Int(secs)
        }
        return TransitJourney(legs: legs, departs: max(now, departs), arrives: arrival)
    }

    /// Typical minutes between departures around this time, from the next few trips.
    private func headway(_ pat: TransitData.Pattern, _ pos: Int, _ day: String, _ departs: Int) -> Int? {
        guard let starts = pat.starts[day], let i = firstIndex(starts, atLeast: departs - pat.offsets[pos]) else { return nil }
        let next = starts[i..<min(starts.count, i + 4)]
        guard next.count >= 2 else { return nil }
        let gaps = zip(next.dropFirst(), next).map { $0 - $1 }
        return max(1, Int((Double(gaps.reduce(0, +)) / Double(gaps.count) / 60).rounded()))
    }
}
