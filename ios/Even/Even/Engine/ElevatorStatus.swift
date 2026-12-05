import Foundation

/// Live BART elevator outages, from BART's advisory API (api.bart.gov, cmd=elev).
/// BART sends them as one sentence, "There is 1 elevator out of service at this time: DELN: Platform - Richmond",
/// so this picks out each station code and the elevator named after it.
enum ElevatorStatus {
    /// BART's published public key ("No strings attached", bart.gov/schedules/developers/api).
    /// BART may refresh it; a registered key keeps working through refreshes.
    static let key = "MW9S-E7SL-26DU-VV8V"

    struct Outage: Hashable {
        let station: String     // BART station code, the same as the GTFS parent station: CIVC, POWL, 16TH
        let elevator: String    // "Street - Hallidie Plaza", "Platform - Richmond"
        var street: Bool { elevator.localizedCaseInsensitiveContains("street") }
    }

    struct Snapshot {
        let outages: [Outage]
        let checked: Date
    }

    static func fetch() async throws -> Snapshot {
        var c = URLComponents(string: "https://api.bart.gov/api/bsa.aspx")!
        c.queryItems = [.init(name: "cmd", value: "elev"), .init(name: "key", value: key), .init(name: "json", value: "y")]
        var req = URLRequest(url: c.url!)
        req.timeoutInterval = 10
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return Snapshot(outages: parse(data), checked: .now)
    }

    /// Every description in the response, read for "CODE: elevator" pairs.
    static func parse(_ data: Data) -> [Outage] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let root = json["root"] as? [String: Any] else { return [] }
        let items: [[String: Any]] = (root["bsa"] as? [[String: Any]]) ?? ((root["bsa"] as? [String: Any]).map { [$0] } ?? [])
        let texts = items.compactMap { item -> String? in
            if let d = item["description"] as? [String: Any] { return d["#cdata-section"] as? String }
            return item["description"] as? String
        }
        return texts.flatMap(outages(in:))
    }

    /// "…at this time: POWL: Street - Hallidie Plaza, 16TH: Platform - Millbrae." -> two outages
    static func outages(in text: String) -> [Outage] {
        guard let re = try? NSRegularExpression(pattern: #"\b([A-Z0-9]{4}):\s*([^,;:]+?)(?=,|;|\.\s|\.$|$|\s+[A-Z0-9]{4}:)"#) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            Outage(station: ns.substring(with: $0.range(at: 1)),
                   elevator: ns.substring(with: $0.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Muni Metro shares these downtown stations, and their street elevators, with BART.
    static let sharedWithMuni = ["CIVC": "Civic Center", "POWL": "Powell", "MONT": "Montgomery", "EMBR": "Embarcadero"]
}
