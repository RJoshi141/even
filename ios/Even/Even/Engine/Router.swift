import Foundation

// Route planning on the phone. A port of web/src/lib/routing.ts, itself a line-by-line port of
// api/routing.py, so all three give the same routes on the same graph.

struct OutsideCoverage: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum Geo {
    /// Meters per degree of longitude and latitude at a latitude (WGS84). At city scale this matches
    /// PostGIS geography distances to well under a meter.
    static func metersPerDegree(_ lat: Double) -> (Double, Double) {
        let a = 6378137.0, e2 = 0.00669437999014
        let phi = lat * .pi / 180
        let w = (1 - e2 * sin(phi) * sin(phi)).squareRoot()
        let m = a * (1 - e2) / (w * w * w), n = a / w
        return (.pi / 180 * n * cos(phi), .pi / 180 * m)
    }

    /// Meters between two [lon, lat] points.
    static func dist(_ a: [Double], _ b: [Double]) -> Double {
        let (kx, ky) = metersPerDegree((a[1] + b[1]) / 2)
        return hypot((b[0] - a[0]) * kx, (b[1] - a[1]) * ky)
    }

    /// A point `meters` east of `p`.
    static func east(of p: GeoPoint, meters: Double) -> GeoPoint {
        let (kx, _) = metersPerDegree(p.lat)
        return GeoPoint(lat: p.lat, lon: p.lon + meters / kx)
    }
}

private func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }

/// Everywhere you can get to from a point in a time, within your limits.
struct ReachResult {
    let origin: GeoPoint
    let seconds: Double
    let radiusM: Double          // how far anyone could go on flat ground in the time
    let sidewalkM: Double        // length of path you can reach
    let nearbyM: Double          // length of all path inside the ring
    let reached: [[[Double]]]    // lines you can get to
    let blocked: [[[Double]]]    // lines inside the ring your limits rule out
    let time: [Double]           // seconds to each node, infinity if out of reach

    var percent: Int { nearbyM > 0 ? Int((sidewalkM / nearbyM * 100).rounded()) : 0 }
}


@MainActor
final class Router {
    let g: SidewalkGraph
    static let maxSnapM = 200.0
    static let inspectRadiusM = 25.0

    init(_ g: SidewalkGraph) { self.g = g }

    // MARK: costs

    /// -1 means impassable that way.
    typealias Cost = (_ edge: Int, _ forward: Bool) -> Double

    // cost in "effective meters": hills, unverified curbs, bad ramps and estimated sidewalks all make an edge feel longer
    private func weight(_ e: Int) -> Double {
        g.length[e] * (1 + abs(g.grade[e]) / 10)
            * (g.curb[e] == "unknown" ? 1.5 : 1)
            * (g.steepRamp[e] || g.poorRamp[e] ? 4 : 1)
            * (g.estimated[e] ? 1.25 : 1)
    }

    private func blocked(_ e: Int, _ p: Profile) -> Bool {
        (p.avoidSteps && g.kind[e] == "steps") || (p.requireRamps && g.curb[e] == "barrier")
    }

    func profileCost(_ p: Profile) -> Cost {
        { [g] e, forward in
            let climb = forward ? g.grade[e] : -g.grade[e]
            if self.blocked(e, p) || climb > p.maxUphill || -climb > p.maxDownhill { return -1 }
            return self.weight(e)
        }
    }

    private var shortestCost: Cost { { [g] e, _ in g.length[e] } }

    /// Seconds to travel an edge one way, or -1 when the profile can't use it that way.
    func travelTime(_ p: Profile) -> Cost {
        { [g] e, forward in
            let climb = forward ? g.grade[e] : -g.grade[e]
            if self.blocked(e, p) || climb > p.maxUphill || -climb > p.maxDownhill { return -1 }
            // uphill slows you down, floor at 40% of flat speed
            return g.length[e] / (p.speedMps * max(0.4, 1 - max(climb, 0) / 20))
        }
    }

    // MARK: dijkstra

    private struct Heap {
        private var keys: [Double] = []
        private var vals: [Int] = []
        var isEmpty: Bool { keys.isEmpty }
        mutating func push(_ k: Double, _ v: Int) {
            var i = keys.count
            keys.append(k); vals.append(v)
            while i > 0 {
                let p = (i - 1) >> 1
                if keys[p] <= k { break }
                keys[i] = keys[p]; vals[i] = vals[p]; i = p
            }
            keys[i] = k; vals[i] = v
        }
        mutating func pop() -> (Double, Int) {
            let top = (keys[0], vals[0])
            let k = keys.removeLast(), v = vals.removeLast()
            if !keys.isEmpty {
                var i = 0
                while true {
                    var c = 2 * i + 1
                    if c >= keys.count { break }
                    if c + 1 < keys.count && keys[c + 1] < keys[c] { c += 1 }
                    if keys[c] >= k { break }
                    keys[i] = keys[c]; vals[i] = vals[c]; i = c
                }
                keys[i] = k; vals[i] = v
            }
            return top
        }
    }

    struct Tree { var dist: [Double]; var via: [Int]; var prev: [Int] }

    /// Directed Dijkstra from src (plus any extra `seeds`, each with a head start cost).
    /// Stops once dst is settled, or once costs pass `limit`.
    func dijkstra(_ cost: Cost, from src: Int, to dst: Int = -1, limit: Double = .infinity,
                  seeds: [(node: Int, cost: Double)] = []) -> Tree {
        let n = g.nodeCount
        var dist = [Double](repeating: .infinity, count: n)
        var via = [Int](repeating: -1, count: n)
        var prev = [Int](repeating: -1, count: n)
        var done = [Bool](repeating: false, count: n)
        dist[src] = 0
        var heap = Heap()
        heap.push(0, src)
        for (s, c) in seeds where c < dist[s] {
            dist[s] = c
            heap.push(c, s)
        }
        while !heap.isEmpty {
            let (d, u) = heap.pop()
            if done[u] { continue }
            if d > limit { break }
            done[u] = true
            if u == dst { break }
            for k in g.adjStart[u]..<g.adjStart[u + 1] {
                let e = g.adjEdge[k]
                let forward = g.source[e] == u
                let c = cost(e, forward)
                if c < 0 { continue }
                let v = forward ? g.target[e] : g.source[e]
                let nd = d + c
                if nd < dist[v] {
                    dist[v] = nd; via[v] = e; prev[v] = u
                    heap.push(nd, v)
                }
            }
        }
        return Tree(dist: dist, via: via, prev: prev)
    }

    /// One edge of a path, with grade and geometry in travel direction.
    private struct Row {
        let edge: Int, kind: String, curb: String?, steep: Bool, poor: Bool
        let length: Double, grade: Double, coords: [[Double]], osm: Int, surface: String?
        let street: String?, side: String?
    }

    private func rows(_ t: Tree, _ src: Int, _ dst: Int) -> [Row] {
        if src == dst || !t.dist[dst].isFinite { return [] }
        var hops: [(Int, Int)] = []
        var v = dst
        while v != src { hops.append((t.via[v], t.prev[v])); v = t.prev[v] }
        return hops.reversed().map { e, from in
            let fwd = g.source[e] == from
            return Row(edge: e, kind: g.kind[e], curb: g.curb[e], steep: g.steepRamp[e], poor: g.poorRamp[e],
                       length: g.length[e], grade: fwd ? g.grade[e] : -g.grade[e], coords: g.coords(e, reversed: !fwd),
                       osm: g.osm[e], surface: g.surface[e], street: g.street[e], side: g.side[e])
        }
    }

    private func path(_ cost: Cost, _ src: Int, _ dst: Int) -> [Row] {
        rows(dijkstra(cost, from: src, to: dst), src, dst)
    }

    // MARK: snapping

    /// Nearest node on the main network.
    private func snap(_ pt: GeoPoint, _ which: String) throws -> (Int, Double) {
        var best = -1, bestD = Double.infinity
        for i in 0..<g.nodeCount where g.main[i] {
            let d = (g.lon[i] - pt.lon) * (g.lon[i] - pt.lon) + (g.lat[i] - pt.lat) * (g.lat[i] - pt.lat)
            if d < bestD { bestD = d; best = i }
        }
        let meters = best < 0 ? .infinity : Geo.dist([g.lon[best], g.lat[best]], [pt.lon, pt.lat])
        if meters > Router.maxSnapM {
            throw OutsideCoverage(message: "Your \(which) is outside San Francisco, the area Even covers so far.")
        }
        return (best, meters)
    }

    // MARK: route

    static func slopeClass(_ grade: Double, _ p: Profile) -> SlopeClass {
        if grade > p.maxUphill || -grade > p.maxDownhill { return .over }
        return abs(grade) < 3 ? .easy : .moderate
    }

    private struct SegmentDraft {
        var kind: String, slope: SlopeClass, grade: Double, length: Double
        var curb: String?, rampIssue: Bool, coords: [[Double]]
    }

    /// Merge consecutive edges that look the same, so the map draws fewer lines.
    private func segments(_ rows: [Row], _ p: Profile) -> [Segment] {
        var out: [SegmentDraft] = []
        for r in rows {
            let cls = Router.slopeClass(r.grade, p)
            if var last = out.last, last.kind == r.kind, last.slope == cls, last.curb == nil, r.curb == nil, !(r.steep || r.poor) {
                last.coords += r.coords.dropFirst()
                last.length = round1(last.length + r.length)
                if abs(r.grade) > abs(last.grade) { last.grade = round1(r.grade) }
                out[out.count - 1] = last
            } else {
                out.append(SegmentDraft(kind: r.kind, slope: cls, grade: round1(r.grade), length: round1(r.length),
                                        curb: r.curb, rampIssue: r.steep || r.poor, coords: r.coords))
            }
        }
        return out.map { Segment(kind: $0.kind, slope: $0.slope, grade: $0.grade, lengthM: $0.length,
                                 curb: $0.curb, rampIssue: $0.rampIssue, coordinates: $0.coords) }
    }

    private func summarize(_ rows: [Row], _ p: Profile) -> (RouteSummary, [String]) {
        let dist = rows.reduce(0) { $0 + $1.length }
        let dur = rows.reduce(0) { $0 + $1.length / (p.speedMps * max(0.4, 1 - max($1.grade, 0) / 20)) }
        let grades = rows.isEmpty ? [0] : rows.map(\.grade)
        // a crosswalk is split into several edges, count each OSM crossing once
        func crosswalks(_ test: (Row) -> Bool) -> Int { Set(rows.filter(test).map(\.osm)).count }

        let s = RouteSummary(
            distanceM: round1(dist),
            durationS: dur.rounded(),
            maxUphill: round1(max(grades.max() ?? 0, 0)),
            maxDownhill: round1(max(-(grades.min() ?? 0), 0)),
            steps: crosswalks { $0.kind == "steps" },
            barrierCurbs: crosswalks { $0.curb == "barrier" },
            unknownCurbs: crosswalks { $0.curb == "unknown" },
            steepRamps: crosswalks { $0.steep },
            poorRamps: crosswalks { $0.poor })
        var breaks: [String] = []
        if s.maxUphill > p.maxUphill { breaks.append("uphill") }
        if s.maxDownhill > p.maxDownhill { breaks.append("downhill") }
        if p.avoidSteps && s.steps > 0 { breaks.append("steps") }
        if p.requireRamps && s.barrierCurbs > 0 { breaks.append("curb") }
        return (s, breaks)
    }

    func plan(from origin: GeoPoint, to destination: GeoPoint, profile p: Profile) throws -> RouteResponse {
        let (src, srcD) = try snap(origin, "starting point")
        let (dst, dstD) = try snap(destination, "destination")
        let cost = profileCost(p)

        var main = path(cost, src, dst)
        var reaches = true
        var gap: Double? = nil
        if main.isEmpty && src != dst {
            // nothing fits the profile all the way, so get as close as the limits allow
            let tree = dijkstra(cost, from: src)
            var near = src, nearD = Double.infinity
            let target = [destination.lon, destination.lat]
            for i in 0..<g.nodeCount where tree.dist[i].isFinite {
                let d = Geo.dist([g.lon[i], g.lat[i]], target)
                if d < nearD { nearD = d; near = i }
            }
            main = rows(tree, src, near)
            reaches = false
            gap = nearD.rounded()
        }
        let short = path(shortestCost, src, dst)

        func route(_ kind: RouteKind, _ r: [Row], _ ok: Bool, _ gp: Double?) -> Route {
            let (summary, breaks) = summarize(r, p)
            return Route(kind: kind, reachesDestination: ok, gapM: gp, fitsProfile: breaks.isEmpty, breaks: breaks,
                         summary: summary, segments: segments(r, p), steps: directions(r, p, reaches: ok))
        }
        let identical = main.map(\.edge) == short.map(\.edge)
        return RouteResponse(profile: p, originSnapM: round1(srcD), destinationSnapM: round1(dstD), identical: identical,
                             routes: [route(.fitsProfile, main, reaches, gap), route(.shortest, short, true, nil)])
    }

    // MARK: tap to inspect

    private func edgeDistance(_ e: Int, _ p: GeoPoint, scaleX: Double) -> Double {
        var best = Double.infinity
        for k in g.geomStart[e]..<(g.geomStart[e + 1] - 1) {
            let ax = g.xy[2 * k], ay = g.xy[2 * k + 1], bx = g.xy[2 * k + 2], by = g.xy[2 * k + 3]
            let dx = (bx - ax) * scaleX, dy = by - ay
            let qx = (p.lon - ax) * scaleX, qy = p.lat - ay
            let len2 = dx * dx + dy * dy
            let t = len2 == 0 ? 0 : max(0, min(1, (qx * dx + qy * dy) / len2))
            best = min(best, hypot(qx - t * dx, qy - t * dy))
        }
        return best
    }

    func inspect(_ pt: GeoPoint, profile p: Profile) -> InspectResponse {
        let empty = InspectResponse(found: false, point: pt, kind: nil, name: nil, surface: nil, grade: nil, lengthM: nil,
                                    curb: nil, rampIssue: false, access: nil, verdict: nil, coordinates: [])
        var best = -1, bestD = Double.infinity
        for e in 0..<g.edgeCount {
            let d = edgeDistance(e, pt, scaleX: 1)
            if d < bestD { bestD = d; best = e }
        }
        if best < 0 { return empty }
        let (kx, ky) = Geo.metersPerDegree(pt.lat)
        if edgeDistance(best, pt, scaleX: kx / ky) * ky > Router.inspectRadiusM { return empty }

        let kind = g.kind[best], grade = g.grade[best], curb = g.curb[best]
        let rampIssue = g.steepRamp[best] || g.poorRamp[best]
        let steep = abs(grade)
        let fwd = grade <= p.maxUphill && -grade <= p.maxDownhill
        let rev = -grade <= p.maxUphill && grade <= p.maxDownhill

        var access: String, verdict: String
        if kind == "steps" && p.avoidSteps {
            access = "none"; verdict = "Steps, not usable with your profile"
        } else if blocked(best, p) {
            access = "none"; verdict = "No curb ramp here, not usable with your profile"
        } else if fwd && rev {
            access = "both_ways"; verdict = "Works both ways for you"
        } else if fwd || rev {
            access = "one_way"
            verdict = steep <= p.maxDownhill ? "Only works going downhill for you" : "Only works going uphill for you"
        } else {
            access = "none"; verdict = "Too steep for you either way"
        }
        if rampIssue && access != "none" { verdict += ". A ramp here is steep or worn" }

        return InspectResponse(found: true, point: pt, kind: kind, name: g.name[best], surface: g.surface[best],
                               grade: round1(steep), lengthM: round1(g.length[best]), curb: curb, rampIssue: rampIssue,
                               access: access, verdict: verdict, coordinates: g.coords(best))
    }

    // MARK: crosswalks around a stop

    /// A crosswalk's curbs, best to worst.
    enum CurbState: Int, Comparable {
        case ramp, unknown, worn, none
        static func < (a: CurbState, b: CurbState) -> Bool { a.rawValue < b.rawValue }
    }

    /// Crosswalks within `m` meters, one per crosswalk with its worst curb, and its midpoint for the map.
    func crossings(near pt: GeoPoint, within m: Double = 60) -> [(point: [Double], curb: CurbState)] {
        let (kx, ky) = Geo.metersPerDegree(pt.lat)
        let dLon = 2 * m / kx, dLat = 2 * m / ky        // cheap box test on an edge's first point first
        var worst: [Int: (edge: Int, curb: CurbState)] = [:]
        for e in 0..<g.edgeCount where g.kind[e] == "crossing" {
            let k = g.geomStart[e]
            if abs(g.xy[2 * k] - pt.lon) > dLon || abs(g.xy[2 * k + 1] - pt.lat) > dLat { continue }
            if edgeDistance(e, pt, scaleX: kx / ky) * ky > m { continue }
            let curb: CurbState = g.curb[e] == "barrier" ? .none
                : g.steepRamp[e] || g.poorRamp[e] ? .worn
                : g.curb[e] == "ramp" || g.curb[e] == "flush" ? .ramp : .unknown
            let key = g.osm[e] != 0 ? g.osm[e] : -(e + 1)      // a crosswalk split into edges counts once
            if let w = worst[key], w.curb >= curb { continue }
            worst[key] = (e, curb)
        }
        return worst.values.map { w in
            let c = g.coords(w.edge)
            return (c[c.count / 2], w.curb)
        }
    }

    // MARK: slope layer

    func pathClass(_ e: Int, _ p: Profile) -> PathClass? {
        let kind = g.kind[e]
        if kind == "elevator" { return nil }
        if kind == "steps" { return .steps }
        if g.curb[e] == "barrier" { return .barrier }
        let a = abs(g.grade[e])
        if a > min(p.maxUphill, p.maxDownhill) { return .over }
        return a >= 3 ? .moderate : .easy
    }

    /// Every path in the area, classed for a profile.
    func network(_ p: Profile) -> [(PathClass, [[Double]])] {
        (0..<g.edgeCount).compactMap { e in pathClass(e, p).map { ($0, g.coords(e)) } }
    }

    // MARK: reach

    /// Part of a line, from fraction a to b of its length.
    private func slice(_ c: [[Double]], _ a: Double, _ b: Double) -> [[Double]] {
        let legs = zip(c, c.dropFirst()).map { Geo.dist($0, $1) }
        let total = max(legs.reduce(0, +), 1e-9)
        func at(_ f: Double) -> ([Double], Int) {
            var want = f * total
            for i in legs.indices {
                if want <= legs[i] || i == legs.count - 1 {
                    let t = legs[i] > 0 ? min(1, want / legs[i]) : 0
                    return ([c[i][0] + (c[i + 1][0] - c[i][0]) * t, c[i][1] + (c[i + 1][1] - c[i][1]) * t], i)
                }
                want -= legs[i]
            }
            return (c[c.count - 1], legs.count - 1)
        }
        let (p0, i0) = at(a), (p1, i1) = at(b)
        return [p0] + Array(c[(i0 + 1)..<(i1 + 1)]) + [p1]
    }

    func reach(from origin: GeoPoint, profile p: Profile, seconds: Double) throws -> ReachResult {
        let (src, _) = try snap(origin, "starting point")
        let cost = travelTime(p)
        let dist = dijkstra(cost, from: src, limit: seconds).dist
        let radius = seconds * p.speedMps
        let here = [g.lon[src], g.lat[src]]

        var reached: [[[Double]]] = [], blocked: [[[Double]]] = []
        var meters = 0.0, nearby = 0.0
        for e in 0..<g.edgeCount where g.kind[e] != "elevator" {
            let mid = g.geomStart[e] + (g.geomStart[e + 1] - g.geomStart[e]) / 2
            let inside = Geo.dist(here, [g.xy[2 * mid], g.xy[2 * mid + 1]]) <= radius
            if inside { nearby += g.length[e] }
            let s = g.source[e], t = g.target[e]
            let fwd = cost(e, true), rev = cost(e, false)
            // how far along the edge you get from each end before time runs out
            let fromS = fwd >= 0 && dist[s] <= seconds ? min(1, (seconds - dist[s]) / max(fwd, 1e-6)) : 0
            let fromT = rev >= 0 && dist[t] <= seconds ? min(1, (seconds - dist[t]) / max(rev, 1e-6)) : 0
            if fromS + fromT >= 1 {
                reached.append(g.coords(e)); meters += g.length[e]
                continue
            }
            if fromS > 0.02 { reached.append(slice(g.coords(e), 0, fromS)); meters += g.length[e] * fromS }
            if fromT > 0.02 { reached.append(slice(g.coords(e), 1 - fromT, 1)); meters += g.length[e] * fromT }
            if fwd < 0 && rev < 0 && inside { blocked.append(g.coords(e)) }
        }
        return ReachResult(origin: origin, seconds: seconds, radiusM: radius, sidewalkM: meters.rounded(),
                           nearbyM: nearby.rounded(), reached: reached, blocked: blocked, time: dist)
    }

    /// Seconds to the reachable sidewalk nearest a point, if one is within `within` meters.
    func timeTo(_ r: ReachResult, _ pt: GeoPoint, within: Double = 60) -> Double? {
        var best: Double? = nil
        for i in 0..<g.nodeCount where r.time[i] <= r.seconds {
            if abs(g.lat[i] - pt.lat) > 0.001 || abs(g.lon[i] - pt.lon) > 0.0013 { continue }
            if Geo.dist([g.lon[i], g.lat[i]], [pt.lon, pt.lat]) > within { continue }
            if best == nil || r.time[i] < best! { best = r.time[i] }
        }
        return best
    }

    // MARK: transit helpers

    /// Seconds from a point to every node (time[i], infinity past `limit`), within the profile's limits.
    /// With `toward`, seconds from every node *to* the point: each edge is costed in the direction you'd
    /// actually travel it, so a hill you'd climb on the way there counts as a climb.
    /// Every sidewalk node within `approachM` of the point joins the search too, costed at the straight-line
    /// walk to it, so a point inside a steep park or a station plaza still connects to the streets around it.
    func walkTimes(_ pt: GeoPoint, profile p: Profile, limit: Double, toward: Bool = false,
                   approachM: Double = 150) throws -> (node: Int, time: [Double], prev: [Int]) {
        let (n, snapM) = try snap(pt, toward ? "destination" : "starting point")
        let base = travelTime(p)
        let cost: Cost = toward ? { e, forward in base(e, !forward) } : base
        var seeds: [(node: Int, cost: Double)] = []
        let dLat = approachM / 110_540, dLon = approachM / (111_320 * cos(pt.lat * .pi / 180))
        for i in 0..<g.nodeCount where g.main[i] && abs(g.lat[i] - pt.lat) < dLat && abs(g.lon[i] - pt.lon) < dLon {
            let m = Geo.dist([g.lon[i], g.lat[i]], [pt.lon, pt.lat])
            if m <= approachM { seeds.append((i, max(0, m - snapM) * 1.25 / p.speedMps)) }
        }
        let tree = dijkstra(cost, from: n, limit: limit, seeds: seeds)
        return (n, tree.dist, tree.prev)
    }

    /// Follow a search tree back to where that branch started: the sidewalk node the walk really leaves from.
    func root(of node: Int, _ prev: [Int]) -> Int {
        var v = node, hops = 0
        while prev[v] >= 0 && hops < g.nodeCount { v = prev[v]; hops += 1 }
        return v
    }

    /// The best time among sidewalk nodes within `within` meters of a point (a parked car, a stop).
    func timeNear(_ pt: GeoPoint, _ time: [Double], within: Double = 40) -> Double? {
        let dLat = within / 110_540, dLon = within / (111_320 * cos(pt.lat * .pi / 180))
        var best: Double?
        for i in 0..<g.nodeCount where time[i].isFinite && abs(g.lat[i] - pt.lat) < dLat && abs(g.lon[i] - pt.lon) < dLon {
            if Geo.dist([g.lon[i], g.lat[i]], [pt.lon, pt.lat]) > within { continue }
            if best == nil || time[i] < best! { best = time[i] }
        }
        return best
    }

        func point(ofNode n: Int) -> GeoPoint { GeoPoint(lat: g.lat[n], lon: g.lon[n]) }

    /// The node with a finite time that's nearest a point, and how far it is.
    func nearestReached(to pt: GeoPoint, _ time: [Double]) -> (point: GeoPoint, meters: Double)? {
        var best = -1, bestD = Double.infinity
        for i in 0..<g.nodeCount where g.main[i] && time[i].isFinite {
            let d = Geo.dist([g.lon[i], g.lat[i]], [pt.lon, pt.lat])
            if d < bestD { bestD = d; best = i }
        }
        return best < 0 ? nil : (point(ofNode: best), bestD)
    }

    // MARK: turn-by-turn

    private static let turnSlight = 20.0, turnFull = 55.0, turnSharp = 150.0
    private static let connectorM = 8.0   // tiny footway links between sidewalk and crosswalk
    private static let sliverM = 12.0     // steps shorter than this fold into their neighbors

    private static func bearing(_ a: [Double], _ b: [Double]) -> Double {
        let lat = (a[1] + b[1]) / 2 * .pi / 180
        let dx = (b[0] - a[0]) * cos(lat), dy = b[1] - a[1]
        return (atan2(dx, dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    private static func cardinal(_ deg: Double) -> String {
        let names = ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]
        return names[Int(floor((deg + 22.5) / 45)) % 8]
    }

    private static func turn(_ delta: Double) -> String {
        let a = abs(delta), side = delta > 0 ? "right" : "left"
        if a < turnSlight { return "straight" }
        if a < turnFull { return "slight_\(side)" }
        if a < turnSharp { return side }
        return "sharp_\(side)"
    }

    private static func headingDelta(_ start: Double, _ end: Double) -> Double {
        (start - end + 540).truncatingRemainder(dividingBy: 360) - 180
    }

    private static let onWords = ["sidewalk": "on the sidewalk", "footway": "on the path", "pedestrian": "through the plaza",
                                  "steps": "up the steps", "elevator": "in the elevator"]
    private static let turnWords = ["straight": "Continue", "slight_left": "Slight left", "slight_right": "Slight right",
                                    "left": "Turn left", "right": "Turn right", "sharp_left": "Sharp left", "sharp_right": "Sharp right"]
    private static let curbWords = ["ramp": "Curb ramps", "flush": "Level with the street", "barrier": "No curb ramp",
                                    "unknown": "Curbs not surveyed"]
    private static let curbRank = ["barrier": 3, "unknown": 2, "flush": 1, "ramp": 0]

    private static func slopeWords(_ g: Double, _ p: Profile) -> String {
        let a = abs(g), way = g > 0 ? "uphill" : "downhill"
        if a < 2 { return "Flat" }
        if (g > 0 && a > p.maxUphill) || (g < 0 && a > p.maxDownhill) { return "Steep \(way), \(String(format: "%.1f", a))%" }
        return "\(a < 5 ? "Gentle" : "Moderate") \(way), \(String(format: "%.1f", a))%"
    }

    private struct Group {
        var kind: String, turn: String, length: Double, grade: Double, curb: String?
        var rampIssue: Bool, surface: String?, startB: Double, endB: Double, at: [Double], end: [Double]
        var street: String?, side: String?
        var then = false
        var thenStreet: String? = nil
        var crossed: [String] = []     // cross streets folded into a straight run along one street
        var crossCurb: String? = nil   // worst curb among those folded crossings
    }

    private static func worse(_ a: String?, _ b: String?) -> String? {
        guard let b else { return a }
        guard let a else { return b }
        return (curbRank[b] ?? 0) > (curbRank[a] ?? 0) ? b : a
    }

    /// Group path edges into human steps: a new step when the kind of path changes, the heading turns,
    /// or the street changes, with tiny connectors folded into their neighbors.
    private func directions(_ rows: [Row], _ p: Profile, reaches: Bool) -> [Step] {
        var groups: [Group] = []
        for r in rows {
            let c = r.coords
            if c.count < 2 { continue }
            let startB = Router.bearing(c[0], c[1]), endB = Router.bearing(c[c.count - 2], c[c.count - 1])
            if var last = groups.last {
                if r.kind == "footway" && r.length < Router.connectorM {
                    last.length += r.length; last.endB = endB   // connector: part of whatever came before
                    groups[groups.count - 1] = last
                    continue
                }
                let t = Router.turn(Router.headingDelta(startB, last.endB))
                let sameLine = t == "straight" || (r.kind == "crossing" && last.kind == "crossing")
                let sameStreet = r.street == nil || last.street == nil || r.street == last.street
                if r.kind == last.kind && sameLine && sameStreet {
                    last.length += r.length
                    last.endB = endB
                    last.end = c[c.count - 1]
                    if abs(r.grade) > abs(last.grade) { last.grade = r.grade }
                    last.curb = Router.worse(last.curb, r.curb)
                    last.rampIssue = last.rampIssue || r.steep || r.poor
                    last.surface = last.surface ?? r.surface
                    last.street = last.street ?? r.street
                    last.side = last.side ?? r.side
                    groups[groups.count - 1] = last
                    continue
                }
                groups.append(Group(kind: r.kind, turn: t, length: r.length, grade: r.grade, curb: r.curb,
                                    rampIssue: r.steep || r.poor, surface: r.surface, startB: startB, endB: endB,
                                    at: c[0], end: c[c.count - 1], street: r.street, side: r.side))
            } else {
                groups.append(Group(kind: r.kind, turn: "straight", length: r.length, grade: r.grade, curb: r.curb,
                                    rampIssue: r.steep || r.poor, surface: r.surface, startB: startB, endB: endB,
                                    at: c[0], end: c[c.count - 1], street: r.street, side: r.side))
            }
        }
        groups = consolidate(groups)

        var steps: [Step] = groups.enumerated().map { i, gr in
            let prevStreet = i > 0 ? groups[i - 1].street : nil
            let nextStreet = i + 1 < groups.count ? groups[i + 1].street : nil
            var maneuver: String, text: String
            if gr.kind == "crossing" {
                // the corner you're at: whichever neighboring street isn't the one being crossed
                let corner = [prevStreet, nextStreet].compactMap { $0 }.first { $0 != gr.street }
                let what = gr.street ?? "the street"
                let at = corner.map { " at \($0)" } ?? ""
                if i == 0 {
                    maneuver = "start"
                    text = "Head \(Router.cardinal(gr.startB)) and cross \(what)\(at)"
                } else {
                    maneuver = "cross"
                    if gr.turn == "straight" {
                        text = corner != nil && gr.street != nil ? "At \(corner!), cross \(what)" : "Cross \(what)"
                    } else {
                        text = "\(Router.turnWords[gr.turn] ?? "Continue") and cross \(what)\(at)"
                    }
                }
                if gr.then {
                    if let ts = gr.thenStreet, ts != gr.street { text += ", then continue on \(ts)" }
                    else { text += ", then continue" }
                }
            } else {
                let place = gr.street.map { "\($0)" }
                let blocks = gr.crossed.isEmpty ? "" : " for \(gr.crossed.count + 1) blocks"
                if i == 0 {
                    maneuver = "start"
                    text = place.map { "Head \(Router.cardinal(gr.startB)) on \($0)\(blocks)" }
                        ?? "Head \(Router.cardinal(gr.startB)) \(Router.onWords[gr.kind] ?? "on the path")"
                } else {
                    maneuver = gr.turn
                    if let place, gr.kind == "sidewalk" {
                        text = gr.turn == "straight" ? "Continue on \(place)\(blocks)"
                            : "\(Router.turnWords[gr.turn] ?? "Continue") onto \(place)\(blocks)"
                    } else {
                        text = "\(Router.turnWords[gr.turn] ?? "Continue") \(Router.onWords[gr.kind] ?? "on the path")"
                    }
                }
            }

            var bits: [String] = []
            if gr.kind != "crossing", gr.street != nil, let side = gr.side {
                bits.append("\(side.prefix(1).uppercased() + side.dropFirst()) side")
            }
            bits.append(Router.slopeWords(gr.grade, p))
            if gr.kind == "crossing" {
                let curb = Router.curbWords[gr.curb ?? "unknown"] ?? Router.curbWords["unknown"]!
                bits.append(curb + (gr.rampIssue && gr.curb != "barrier" ? ", one is steep or worn" : ""))
            } else if !gr.crossed.isEmpty {
                let names = gr.crossed.filter { !$0.isEmpty }
                let shown = names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " and \(names.count - 3) more" : "")
                if !shown.isEmpty { bits.append("Crossing \(shown)") }
                let curb = Router.curbWords[gr.crossCurb ?? "unknown"] ?? Router.curbWords["unknown"]!
                bits.append(curb + (gr.rampIssue && gr.crossCurb != "barrier" ? ", one is steep or worn" : ""))
            } else if let surf = gr.surface {
                let words = surf.replacingOccurrences(of: "_", with: " ").lowercased()
                bits.append(words.prefix(1).uppercased() + words.dropFirst())
            }
            return Step(maneuver: maneuver, instruction: text, detail: bits.joined(separator: " · "),
                        lengthM: round1(gr.length), grade: round1(gr.grade), slope: Router.slopeClass(gr.grade, p),
                        kind: gr.kind, curb: gr.kind == "crossing" ? gr.curb : gr.crossCurb, coordinate: gr.at)
        }
        if let last = groups.last {
            steps.append(Step(maneuver: "arrive",
                              instruction: reaches ? "Arrive at your destination" : "The closest point within your limits",
                              detail: nil, lengthM: 0, grade: 0, slope: .easy, kind: nil, curb: nil, coordinate: last.end))
        }
        return steps
    }

    /// Fewer, more meaningful steps: slivers fold into the step before them, straight runs along one
    /// street absorb the cross streets they pass ("Continue on Valencia St for 3 blocks"), and a crossing
    /// followed by sidewalk straight ahead becomes "Cross the street, then continue".
    private func consolidate(_ groups: [Group]) -> [Group] {
        var out: [Group] = []
        for (i, var cur) in groups.enumerated() {
            let isLast = i == groups.count - 1
            if var prev = out.last, cur.kind != "crossing", cur.length < Router.sliverM, !isLast {
                prev.length += cur.length   // fold; keep prev.endB so the next turn still counts
                out[out.count - 1] = prev
                continue
            }
            if let prev = out.last { cur.turn = Router.turn(Router.headingDelta(cur.startB, prev.endB)) }

            // straight across a cross street and on along the same street: one step, more blocks
            if var prev = out.last, prev.kind == "sidewalk", prev.street != nil, cur.kind == "crossing",
               cur.turn == "straight", cur.street != prev.street, !isLast {
                let next = groups[i + 1]
                let nextTurn = Router.turn(Router.headingDelta(next.startB, cur.endB))
                if next.kind == "sidewalk", next.street == nil || next.street == prev.street, nextTurn == "straight" {
                    prev.length += cur.length
                    prev.crossed.append(cur.street ?? "")
                    prev.crossCurb = Router.worse(prev.crossCurb, cur.curb ?? "unknown")
                    prev.rampIssue = prev.rampIssue || cur.rampIssue
                    if abs(cur.grade) > abs(prev.grade) { prev.grade = cur.grade }
                    prev.endB = cur.endB; prev.end = cur.end
                    out[out.count - 1] = prev
                    continue
                }
            }
            if var prev = out.last, prev.kind == "crossing", !prev.then, cur.kind == "sidewalk", cur.turn == "straight" {
                prev.then = true
                prev.thenStreet = cur.street
                prev.length += cur.length
                if abs(cur.grade) > abs(prev.grade) { prev.grade = cur.grade }
                prev.endB = cur.endB; prev.end = cur.end
                prev.surface = prev.surface ?? cur.surface
                out[out.count - 1] = prev
                continue
            }
            if var prev = out.last, prev.kind == cur.kind, cur.turn == "straight", cur.kind != "crossing",
               cur.street == nil || prev.street == nil || cur.street == prev.street {
                prev.length += cur.length   // two straight pieces of the same thing on the same street
                if abs(cur.grade) > abs(prev.grade) { prev.grade = cur.grade }
                prev.endB = cur.endB; prev.end = cur.end
                prev.street = prev.street ?? cur.street
                prev.side = prev.side ?? cur.side
                prev.crossed += cur.crossed
                prev.crossCurb = Router.worse(prev.crossCurb, cur.crossCurb)
                out[out.count - 1] = prev
                continue
            }
            out.append(cur)
        }
        return out
    }
}
