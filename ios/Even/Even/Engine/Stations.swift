import Foundation

/// Rail stations in the covered area, from OpenStreetMap (© OpenStreetMap contributors, ODbL).
/// The same list as web/src/lib/stations.ts.
struct RailStation: Identifiable, Hashable {
    let name: String
    let lines: String
    let point: GeoPoint
    var id: String { name }

    static let all: [RailStation] = [
        .init(name: "Civic Center", lines: "BART · Muni Metro", point: .init(lat: 37.77936, lon: -122.41396)),
        .init(name: "Powell Street", lines: "BART · Muni Metro", point: .init(lat: 37.78471, lon: -122.40718)),
        .init(name: "Montgomery Street", lines: "BART · Muni Metro", point: .init(lat: 37.78923, lon: -122.40147)),
        .init(name: "Embarcadero", lines: "BART · Muni Metro", point: .init(lat: 37.79285, lon: -122.3969)),
        .init(name: "16th Street Mission", lines: "BART", point: .init(lat: 37.76507, lon: -122.41968)),
        .init(name: "24th Street Mission", lines: "BART", point: .init(lat: 37.75225, lon: -122.41845)),
        .init(name: "Van Ness", lines: "Muni Metro", point: .init(lat: 37.77519, lon: -122.41926)),
        .init(name: "Church Street", lines: "Muni Metro", point: .init(lat: 37.76727, lon: -122.42926)),
        .init(name: "Union Square/Market Street", lines: "Muni Central Subway", point: .init(lat: 37.78685, lon: -122.40645)),
        .init(name: "Yerba Buena/Moscone", lines: "Muni Central Subway", point: .init(lat: 37.78223, lon: -122.40173)),
        .init(name: "Chinatown-Rose Pak", lines: "Muni Central Subway", point: .init(lat: 37.79481, lon: -122.40807)),
        .init(name: "Fourth/Brannan", lines: "Muni T", point: .init(lat: 37.77868, lon: -122.39699)),
        .init(name: "4th & King", lines: "Caltrain · Muni N, T", point: .init(lat: 37.77637, lon: -122.39494)),
        .init(name: "22nd Street", lines: "Caltrain", point: .init(lat: 37.75728, lon: -122.3924)),
        .init(name: "Church & 18th Street", lines: "Muni J", point: .init(lat: 37.7613, lon: -122.42834)),
        .init(name: "Church & 24th Street", lines: "Muni J", point: .init(lat: 37.7517, lon: -122.42745)),
    ]
}

/// A station inside the reach ring, and whether (and how fast) you can get to it.
struct ReachStation: Identifiable, Hashable {
    let station: RailStation
    let minutes: Int?
    var reached: Bool { minutes != nil }
    var id: String { station.name }
}
