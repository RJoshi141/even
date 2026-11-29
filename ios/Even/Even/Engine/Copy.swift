import Foundation

// Plain-language lines about a route, the same words as the web app (web/src/lib/copy.ts).

extension Preset {
    /// Mirrors PRESETS in api/models.py.
    var profile: Profile {
        switch self {
        case .manualWheelchair: Profile(maxUphill: 5, maxDownhill: 8, avoidSteps: true, requireRamps: true, speedMps: 1.0)
        case .powerWheelchair: Profile(maxUphill: 8, maxDownhill: 8, avoidSteps: true, requireRamps: true, speedMps: 1.3)
        case .walker: Profile(maxUphill: 8, maxDownhill: 5, avoidSteps: true, requireRamps: true, speedMps: 0.8)
        case .stroller: Profile(maxUphill: 12, maxDownhill: 8, avoidSteps: true, requireRamps: false, speedMps: 1.2)
        }
    }

    /// "Max roll" for chairs, "max stroll" for strollers, "max walk" otherwise.
    var verb: String {
        switch self {
        case .manualWheelchair, .powerWheelchair: "roll"
        case .stroller: "stroll"
        case .walker: "walk"
        }
    }
}

enum Copy {
    static func verdict(_ r: Route) -> String {
        if r.fitsProfile { return "Fits you" }
        guard r.breaks.count == 1 else { return "Breaks \(r.breaks.count) of your limits" }
        switch r.breaks[0] {
        case "uphill": return "Too steep uphill"
        case "downhill": return "Too steep downhill"
        case "steps": return "Has steps"
        case "curb": return "A curb has no ramp"
        default: return "Breaks a limit"
        }
    }

    enum WatchKind { case warn, mod, unk }
    struct WatchItem: Hashable { let kind: WatchKind; let glyph: String; let text: String }

    private static func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    static func watchFor(_ r: Route) -> [WatchItem] {
        let s = r.summary
        var out: [WatchItem] = []
        if s.barrierCurbs > 0 { out.append(.init(kind: .warn, glyph: "×", text: "\(plural(s.barrierCurbs, "crossing has", "crossings have")) no curb ramp")) }
        if s.steps > 0 { out.append(.init(kind: .warn, glyph: "≡", text: plural(s.steps, "set of steps", "sets of steps"))) }
        if s.steepRamps > 0 { out.append(.init(kind: .mod, glyph: "!", text: "\(plural(s.steepRamps, "curb ramp is", "curb ramps are")) steeper than the ADA limit")) }
        if s.poorRamps > 0 { out.append(.init(kind: .mod, glyph: "!", text: "\(plural(s.poorRamps, "curb ramp is", "curb ramps are")) worn or damaged")) }
        if s.unknownCurbs > 0 { out.append(.init(kind: .unk, glyph: "?", text: "\(plural(s.unknownCurbs, "crossing hasn't", "crossings haven't")) been surveyed yet")) }
        return out
    }

    /// Why not the obvious way, in one line.
    static func avoided(_ res: RouteResponse) -> String? {
        if res.identical { return "This is also the shortest way." }
        guard let route = res.routes.first(where: { $0.kind == .fitsProfile }),
              let shortest = res.routes.first(where: { $0.kind == .shortest }), !shortest.fitsProfile else { return nil }
        let diff = route.summary.distanceM - shortest.summary.distanceM
        let shorter = diff > 15 ? "\(Format.distance(diff)) shorter" : "about the same length"
        let why: [String: String] = [
            "uphill": "climbs \(Format.percent(shortest.summary.maxUphill))",
            "downhill": "drops \(Format.percent(shortest.summary.maxDownhill))",
            "steps": "has steps",
            "curb": "crosses where there is no curb ramp",
        ]
        let reasons = shortest.breaks.compactMap { why[$0] }
        let list = reasons.count > 1 ? reasons.dropLast().joined(separator: ", ") + " and " + reasons.last! : (reasons.first ?? "breaks your limits")
        return "The shortest way is \(shorter) but \(list), so Even avoids it."
    }
}
