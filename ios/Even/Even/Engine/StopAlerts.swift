import Foundation

/// Muni service alerts from 511.org (servicealerts, agency SF): stops moved or closed, detours.
/// One request covers all of Muni, so it's fetched at most every 5 minutes and shared by every stop.
enum StopAlerts {
    struct Alert: Hashable {
        let stops: Set<String>      // 511 stop codes, the same as TransitData.stopCode
        let routes: Set<String>     // GTFS short names: "29", "N"
        let header: String
        let detail: String
    }

    struct Snapshot {
        let alerts: [Alert]
        let checked: Date
    }

    static let minAge: TimeInterval = 300
    private static var last: Snapshot?

    static func fetch() async throws -> Snapshot {
        if let s = last, Date.now.timeIntervalSince(s.checked) < minAge { return s }
        guard let key = Secrets.key511 else { throw Arrivals.Problem.noKey }
        var c = URLComponents(string: "https://api.511.org/transit/servicealerts")!
        c.queryItems = [.init(name: "api_key", value: key), .init(name: "agency", value: "SF"),
                        .init(name: "format", value: "json")]
        var req = URLRequest(url: c.url!)
        req.timeoutInterval = 10
        let (data, resp) = try await URLSession.shared.data(for: req)
        switch (resp as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 429: throw Arrivals.Problem.rateLimited
        default: throw Arrivals.Problem.failed
        }
        let snap = Snapshot(alerts: parse(data), checked: .now)
        last = snap
        return snap
    }

    /// GTFS-realtime alerts as 511's JSON: Entities[].Alert, only those active right now.
    static func parse(_ raw: Data) -> [Alert] {
        let data = raw.starts(with: [0xEF, 0xBB, 0xBF]) ? raw.dropFirst(3) : raw
        guard let json = try? JSONSerialization.jsonObject(with: Data(data)) as? [String: Any],
              let entities = json["Entities"] as? [[String: Any]] else { return [] }
        let now = Date.now.timeIntervalSince1970
        func english(_ v: Any?) -> String {
            let tr = (v as? [String: Any])?["Translations"] as? [[String: Any]] ?? []
            let t = tr.first { ($0["Language"] as? String ?? "en") == "en" } ?? tr.first
            return (t?["Text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return entities.compactMap { e -> Alert? in
            guard let a = e["Alert"] as? [String: Any] else { return nil }
            let periods = a["ActivePeriods"] as? [[String: Any]] ?? []
            let active = periods.isEmpty || periods.contains { p in
                ((p["Start"] as? Double) ?? 0) <= now && now <= ((p["End"] as? Double) ?? .infinity)
            }
            let ents = a["InformedEntities"] as? [[String: Any]] ?? []
            let header = english(a["HeaderText"])
            guard active, !header.isEmpty else { return nil }
            let detail = english(a["DescriptionText"])
            return Alert(stops: Set(ents.compactMap { $0["StopId"] as? String }),
                         routes: Set(ents.compactMap { $0["RouteId"] as? String }),
                         header: header, detail: detail == header ? "" : detail)
        }
    }
}
