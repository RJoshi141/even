import Foundation

/// Muni Metro subway elevators, from the status page SFMTA's station agents update (sfmta.com/elevators).
/// Not an official API: the page embeds sfmta.com/elevator-status/elevatorstatus.php, which this reads.
/// If it ever stops parsing, fetch throws and nothing gets closed.
enum MuniElevators {
    struct Station: Hashable {
        let name: String            // "Powell Station", "Union Square / Market Street Station"
        let accessible: Bool        // SFMTA's own verdict for the whole station
        let out: [String]           // elevators not in service: "Market & 4th - Street Elevator"
    }

    struct Snapshot {
        let stations: [Station]
        let checked: Date
    }

    static let url = URL(string: "https://www.sfmta.com/elevator-status/elevatorstatus.php?src=prod")!

    static func fetch() async throws -> Snapshot {
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let stations = parse(String(decoding: data, as: UTF8.self))
        guard !stations.isEmpty else { throw URLError(.cannotParseResponse) }
        return Snapshot(stations: stations, checked: .now)
    }

    static func parse(_ html: String) -> [Station] {
        // the brief list: <a href="#Pow">Powell Station</a><span class="accessible ok" ...>
        guard let brief = try? NSRegularExpression(pattern: ##"<a href="#\w+">([^<]+)</a>\s*<span class="accessible ([^"]*)""##) else { return [] }
        let ns = html as NSString
        let verdicts: [(String, Bool)] = brief.matches(in: html, range: NSRange(location: 0, length: ns.length)).map {
            let name = decode(ns.substring(with: $0.range(at: 1))).trimmingCharacters(in: .whitespaces)
            let cls = ns.substring(with: $0.range(at: 2)).split(separator: " ")
            return (name, cls.contains("ok"))
        }
        // the details: each station's section follows "Current station status", one table row per elevator,
        // <b class="tablesaw-cell-label">Elevator</b>Name</td> ... <span class="status ok"
        guard let row = try? NSRegularExpression(pattern:
            ##"cell-label">Elevator</b>\s*([^<]+?)\s*</td>\s*<td>\s*<b[^>]*>Status</b>\s*<span class="status ([^"]*)""##) else { return [] }
        let parts = html.components(separatedBy: "Current station status")
        var out: [String: [String]] = [:]
        for k in parts.indices.dropFirst() {
            // the station is the brief-list name mentioned last before this section
            let before = parts[k - 1]
            guard let st = verdicts.map(\.0).max(by: { pos($0, in: before) < pos($1, in: before) }),
                  pos(st, in: before) >= 0 else { continue }
            let part = parts[k] as NSString
            for m in row.matches(in: parts[k], range: NSRange(location: 0, length: part.length))
            where !part.substring(with: m.range(at: 2)).split(separator: " ").contains("ok") {
                out[st, default: []].append(decode(part.substring(with: m.range(at: 1))))
            }
        }
        return verdicts.map { Station(name: $0.0, accessible: $0.1, out: out[$0.0] ?? []) }
    }

    /// Where a name last appears in some text, -1 if it doesn't.
    private static func pos(_ name: String, in text: String) -> Int {
        guard let r = text.range(of: name, options: .backwards) else { return -1 }
        return text.distance(from: text.startIndex, to: r.lowerBound)
    }

    private static func decode(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    /// The words a station's GTFS stops share: "Powell Station" -> "Powell", "Union Square / Market Street Station" -> "Union Square".
    static func key(_ name: String) -> String {
        let base = name.replacingOccurrences(of: " Station", with: "")
        return base.components(separatedBy: " / ").first!.components(separatedBy: " - ").first!.trimmingCharacters(in: .whitespaces)
    }
}
