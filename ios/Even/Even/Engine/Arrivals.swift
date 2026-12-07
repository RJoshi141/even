import Foundation

/// Live Muni arrivals from 511.org (StopMonitoring, agency SF), for the stop card.
/// The key allows 60 requests an hour, so a stop is fetched at most once a minute, only while its card is open
/// (Plan refreshes it every 2 minutes; stop alerts take up to 12 more an hour).
enum Arrivals {
    struct Arrival {
        let line: String            // "1", "N": the same as the GTFS short name
        let display: String         // "Drumm + Clay": the same wording as the GTFS headsign
        let expected: Date
    }

    struct Snapshot {
        let arrivals: [Arrival]     // soonest first
        let checked: Date
    }

    enum Problem: Error { case noKey, rateLimited, failed }

    static let minAge: TimeInterval = 60
    private static var cache: [String: Snapshot] = [:]

    /// `code` is the stop's GTFS stop_code (14015), which is what 511 calls stopcode.
    static func fetch(_ code: String) async throws -> Snapshot {
        if let s = cache[code], Date.now.timeIntervalSince(s.checked) < minAge { return s }
        guard let key = Secrets.key511 else { throw Problem.noKey }
        var c = URLComponents(string: "https://api.511.org/transit/StopMonitoring")!
        c.queryItems = [.init(name: "api_key", value: key), .init(name: "agency", value: "SF"),
                        .init(name: "stopcode", value: code), .init(name: "format", value: "json")]
        var req = URLRequest(url: c.url!)
        req.timeoutInterval = 10
        let (data, resp) = try await URLSession.shared.data(for: req)
        switch (resp as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 429: throw Problem.rateLimited
        default: throw Problem.failed
        }
        let snap = Snapshot(arrivals: parse(data), checked: .now)
        cache[code] = snap
        return snap
    }

    static func parse(_ raw: Data) -> [Arrival] {
        // 511 starts its JSON with a byte order mark
        let data = raw.starts(with: [0xEF, 0xBB, 0xBF]) ? raw.dropFirst(3) : raw
        guard let json = try? JSONSerialization.jsonObject(with: Data(data)) as? [String: Any],
              let sd = json["ServiceDelivery"] as? [String: Any],
              let smd = sd["StopMonitoringDelivery"] as? [String: Any],
              let visits = smd["MonitoredStopVisit"] as? [[String: Any]] else { return [] }
        let iso = ISO8601DateFormatter()
        let soon = Date.now.addingTimeInterval(-30)
        return visits.compactMap { v -> Arrival? in
            guard let j = v["MonitoredVehicleJourney"] as? [String: Any],
                  let line = j["LineRef"] as? String,
                  let call = j["MonitoredCall"] as? [String: Any] else { return nil }
            let time = [call["ExpectedArrivalTime"], call["ExpectedDepartureTime"], call["AimedArrivalTime"]]
                .lazy.compactMap { ($0 as? String).flatMap(iso.date(from:)) }.first
            guard let time, time > soon else { return nil }
            return Arrival(line: line, display: (call["DestinationDisplay"] as? String) ?? "", expected: time)
        }
        .sorted { $0.expected < $1.expected }
    }
}
