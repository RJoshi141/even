import Foundation

/// The sidewalk graph exported by pipeline/export_web.py: the same file the web app routes on,
/// bundled into the app so routing works offline with no server.
final class SidewalkGraph {
    private struct File: Decodable {
        struct Nodes: Decodable { let lon: [Int]; let lat: [Int]; let main: [Int] }
        struct Edges: Decodable {
            let s: [Int], t: [Int], osm: [Int], kind: [Int], len: [Int], grade: [Int]
            let curb: [Int], flags: [Int], surface: [Int], name: [Int], gn: [Int], g: [Int]
            let street: [Int]?, side: [Int]?     // from name_edges.py, missing in older files
        }
        let kinds: [String]
        let curbs: [String]
        let surfaces: [String]
        let names: [String]
        let streets: [String]?
        let sides: [String]?
        let nodes: Nodes
        let edges: Edges
    }

    let nodeCount: Int
    let edgeCount: Int
    // nodes
    let lon: [Double]
    let lat: [Double]
    let main: [Bool]
    // edges
    let source: [Int]
    let target: [Int]
    let osm: [Int]
    let length: [Double]
    let grade: [Double]          // percent, source -> target
    let kind: [String]
    let curb: [String?]
    let steepRamp: [Bool]
    let poorRamp: [Bool]
    let estimated: [Bool]        // sidewalk the pipeline filled in with no map or city data behind it
    let street: [String?]        // street alongside a sidewalk, or the street a crosswalk crosses
    let side: [String?]          // north | east | south | west side of that street
    let surface: [String?]
    let name: [String?]
    let geomStart: [Int]         // edge i's points are xy[2*geomStart[i] ..< 2*geomStart[i+1]]
    let xy: [Double]
    // edges touching each node
    let adjStart: [Int]
    let adjEdge: [Int]

    enum LoadError: LocalizedError {
        case missing
        var errorDescription: String? { "The sidewalk map data is missing from the app. Run pipeline/export_web.py, then build again." }
    }

    static func loadBundled() throws -> SidewalkGraph {
        // citywide graph first, the old Downtown/SoMa/Mission one as a fallback
        guard let url = Bundle.main.url(forResource: "graph-sf", withExtension: "json")
                ?? Bundle.main.url(forResource: "graph-sf-core", withExtension: "json") else { throw LoadError.missing }
        return try SidewalkGraph(data: Data(contentsOf: url))
    }

    init(data: Data) throws {
        let f = try JSONDecoder().decode(File.self, from: data)
        let n = f.nodes.lon.count, m = f.edges.s.count
        nodeCount = n
        edgeCount = m
        lon = f.nodes.lon.map { Double($0) / 1e6 }
        lat = f.nodes.lat.map { Double($0) / 1e6 }
        main = f.nodes.main.map { $0 != 0 }

        let e = f.edges
        source = e.s
        target = e.t
        osm = e.osm
        length = e.len.map { Double($0) / 100 }
        grade = e.grade.map { Double($0) / 1e4 }
        kind = e.kind.map { f.kinds[$0] }
        curb = e.curb.map { $0 < 0 ? nil : f.curbs[$0] }
        steepRamp = e.flags.map { $0 & 1 != 0 }
        poorRamp = e.flags.map { ($0 >> 1) & 1 != 0 }
        estimated = e.flags.map { ($0 >> 2) & 1 != 0 }
        let streetNames = f.streets ?? [], sideNames = f.sides ?? []
        street = e.street.map { $0.map { $0 < 0 ? nil : streetNames[$0] } } ?? Array(repeating: nil, count: m)
        side = e.side.map { $0.map { $0 < 0 ? nil : sideNames[$0] } } ?? Array(repeating: nil, count: m)
        surface = e.surface.map { $0 < 0 ? nil : f.surfaces[$0] }
        name = e.name.map { $0 < 0 ? nil : f.names[$0] }

        var starts = [Int](repeating: 0, count: m + 1)
        for i in 0..<m { starts[i + 1] = starts[i] + e.gn[i] }
        geomStart = starts

        // geometry is delta encoded across the whole file
        var pts = [Double](repeating: 0, count: e.g.count)
        var x = 0, y = 0
        var i = 0
        while i + 1 < e.g.count {
            x += e.g[i]; y += e.g[i + 1]
            pts[i] = Double(x) / 1e6
            pts[i + 1] = Double(y) / 1e6
            i += 2
        }
        xy = pts

        var degree = [Int](repeating: 0, count: n + 1)
        for k in 0..<m where e.s[k] != e.t[k] {   // a loop never helps a route
            degree[e.s[k] + 1] += 1
            degree[e.t[k] + 1] += 1
        }
        for k in 0..<n { degree[k + 1] += degree[k] }
        adjStart = degree
        var fill = Array(degree.prefix(n))
        var adj = [Int](repeating: 0, count: degree[n])
        for k in 0..<m where e.s[k] != e.t[k] {
            adj[fill[e.s[k]]] = k; fill[e.s[k]] += 1
            adj[fill[e.t[k]]] = k; fill[e.t[k]] += 1
        }
        adjEdge = adj
    }

    /// An edge's points as [lon, lat] pairs, optionally in reverse.
    func coords(_ e: Int, reversed: Bool = false) -> [[Double]] {
        var out: [[Double]] = []
        out.reserveCapacity(geomStart[e + 1] - geomStart[e])
        for k in geomStart[e]..<geomStart[e + 1] { out.append([xy[2 * k], xy[2 * k + 1]]) }
        return reversed ? out.reversed() : out
    }
}
