import Foundation

/// Blue zones: disabled parking on the street, from SFMTA's sign inventory (pipeline/fetch_blue_zones.py).
struct BlueZones {
    struct Spot: Identifiable, Decodable {
        let lon: Double
        let lat: Double
        let street: String
        let block: Int?
        let side: String?        // "east", "north"... the side of the street it's on
        let from: String
        let to: String
        let van: Bool            // van accessible: room for a side lift
        var id: String { "\(lon),\(lat)" }
        var point: GeoPoint { GeoPoint(lat: lat, lon: lon) }

        /// "Pierce St, east side"
        var title: String { side.map { "\(street), \($0) side" } ?? street }
        /// "800 block, Fulton St to McAllister St"
        var subtitle: String {
            let between = from.isEmpty || to.isEmpty ? nil : "\(from) to \(to)"
            return [block.map { "\($0) block" }, between].compactMap { $0 }.joined(separator: ", ")
        }
    }

    let spots: [Spot]
    let asOf: String

    private struct File: Decodable { let asOf: String; let spots: [Spot] }

    static func loadBundled() -> BlueZones? {
        guard let url = Bundle.main.url(forResource: "parking-sf", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let f = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        return BlueZones(spots: f.spots, asOf: f.asOf)
    }

    /// Spots within `meters` of a point, nearest first.
    func near(_ p: GeoPoint, within meters: Double) -> [(spot: Spot, meters: Double)] {
        spots.map { ($0, Geo.dist([$0.lon, $0.lat], [p.lon, p.lat])) }
            .filter { $0.1 <= meters }
            .sorted { $0.1 < $1.1 }
    }
}

/// An open blue zone, as its card shows it: the curb you'd get out onto, and the way from there.
struct ParkingInfo {
    struct Option: Identifiable {
        let spot: BlueZones.Spot
        let seconds: Double?     // to the target within your limits, nil when there's no way
        let curbGrade: Double?   // the sidewalk where you get out
        var id: String { spot.id }
    }
    let spot: BlueZones.Spot
    let target: String           // "Mission Dolores Park", where the times are to
    let options: [Option]        // the open one first, then the closest others
    var open: Option? { options.first { $0.id == spot.id } }
}
