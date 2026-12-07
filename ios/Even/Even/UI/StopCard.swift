import SwiftUI

/// A tapped stop: who can board, what leaves next, and the crosswalks you'd use to get there.
struct StopCard: View {
    let info: StopInfo
    let plan: Plan
    @AccessibilityFocusState private var titleFocused: Bool

    static let maxRows = 4

    private var ok: Bool { info.boarding == .ok }

    private var verdict: String {
        switch info.boarding {
        case .ok:
            if info.kind == "BART station" { return "You can board here. Every BART station has elevators." }
            if info.kind == "Bus stop" { return "You can board here. Muni buses kneel or have a ramp." }
            return "You can board here."
        case .steep: return "The sidewalk here is \(Format.percent(info.slope)), too steep for a bus ramp."
        case .platform: return "Not an accessible platform."
        case .closed: return "An elevator is out here right now."
        }
    }

    private var curbs: (ramps: Int, worn: Int, unknown: Int, none: Int) {
        let c = info.crossings.map(\.curb)
        return (c.filter { $0 == .ramp }.count, c.filter { $0 == .worn }.count,
                c.filter { $0 == .unknown }.count, c.filter { $0 == .none }.count)
    }

    private var curbLine: String {
        let c = curbs
        guard !info.crossings.isEmpty else { return "No crosswalks mapped within 60 m." }
        let parts = [c.ramps > 0 ? "\(c.ramps) with ramps" : nil, c.worn > 0 ? "\(c.worn) worn or steep" : nil,
                     c.unknown > 0 ? "\(c.unknown) not surveyed" : nil, c.none > 0 ? "\(c.none) with no ramp" : nil]
        return "Crosswalks within 60 m: " + parts.compactMap { $0 }.joined(separator: ", ") + ". Marked on the map."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(info.kind).font(.evenFixed(11, .bold)).tracking(1.4).textCase(.uppercase).foregroundStyle(Color.darkMute)
                    Text(info.name).font(.even(.title3, .bold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityLabel("\(info.kind), \(info.name)")
                        .accessibilityFocused($titleFocused)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Circle().fill(ok ? Color.slopeEasy : Color.signRed).frame(width: 8, height: 8)
                        Text(verdict).font(.even(.footnote)).foregroundStyle(Color.darkMute)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                Button { withAnimation(.snappy) { plan.closeStop() } } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 32, height: 32).background(Color.darkRaised, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            alertList
            departures

            HStack(spacing: 8) {
                fact("Sidewalk", Format.percent(info.slope))
                fact("Curb ramps", info.crossings.isEmpty ? "None near" : "\(curbs.ramps) of \(info.crossings.count)")
            }
            Text(curbLine).font(.even(.caption)).foregroundStyle(Color.darkMute)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                action("A", "Start here", primary: false) { plan.move(.origin, to: place) }
                if plan.mode == .route {
                    action("B", "Go here", primary: true) { plan.move(.destination, to: place) }
                }
            }
            Text("\(liveNote) Muni data reproduced with permission granted by the City and County of San Francisco.")
                .font(.even(.caption2)).foregroundStyle(Color.darkMute)
                .fixedSize(horizontal: false, vertical: true)     // the attribution must show in full
        }
        .padding(16)
        .background(Color.darkPanel, in: RoundedRectangle(cornerRadius: 14))
        .environment(\.colorScheme, .dark)
        .onChange(of: info.name) { if !info.name.isEmpty { titleFocused = true } }    // the card fills in a beat after it opens
    }

    /// Muni's own notices for this stop: moved, closed, detoured. Amber, above the times.
    @ViewBuilder private var alertList: some View {
        let list = plan.alerts(for: info.mark)
        let elevators = plan.elevatorsOut(at: info.mark)
        if info.boarding == .closed {
            ElevatorBanner(level: .closed, title: "Elevator out, no step-free way in",
                           note: "Even plans around this station until it's fixed.")
        } else if !elevators.isEmpty {
            ElevatorBanner(level: .out, title: "Elevator out", lines: elevators, note: "Station still open. Use another entrance.")
        }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(list.prefix(2), id: \.self) { a in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11, weight: .bold))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(a.header).font(.even(.footnote, .bold))
                            if !a.detail.isEmpty {
                                Text(a.detail).font(.even(.caption)).opacity(0.85).lineLimit(2)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Color(hex: 0xE0A100))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Muni alert: \(a.header)")
                    .accessibilityHint(a.detail)
                }
                if list.count > 2 {
                    Text("+ \(list.count - 2) more alerts").font(.even(.caption, .semibold)).foregroundStyle(Color.darkMute)
                }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.darkRaised, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    /// Live arrivals for a row: same line, same destination wording (511 uses the GTFS headsigns).
    private func liveTimes(_ d: TransitData.Departure) -> [Date]? {
        guard case let .loaded(snap) = plan.live, d.line.agency == 0 else { return nil }
        let t = snap.arrivals.filter { $0.line == d.line.short && $0.display == d.headsign }.map(\.expected)
        return t.isEmpty ? nil : Array(t.prefix(2))
    }

    private var liveNote: String {
        switch plan.live {
        case .loaded(let s): "Live times from 511.org, checked \(s.checked.formatted(date: .omitted, time: .shortened)), else scheduled."
        case .failed: "Couldn't get live times, showing the schedule."
        default: "Scheduled times."
        }
    }

    private var place: Place { Place(name: info.name, point: info.mark.point) }

    // MARK: lines

    @ViewBuilder private var departures: some View {
        let now = TransitData.secondsOfDay(.now)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(info.departures.prefix(StopCard.maxRows).enumerated()), id: \.offset) { _, row in
                departureRow(row, now: now)
            }
            if info.departures.count > StopCard.maxRows {
                Text("+ \(info.departures.count - StopCard.maxRows) more").font(.even(.caption, .semibold)).foregroundStyle(Color.darkMute)
            }
        }
    }

    private func departureRow(_ row: StopInfo.Row, now: Int) -> some View {
        let d = row.departure
        let usable = row.boarding == .ok
        return HStack(spacing: 10) {
            LineBadge(line: d.line, size: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text("To \(d.headsign)").font(.even(.subheadline, .bold)).foregroundStyle(.white).lineLimit(1)
                if !usable {
                    Text(reason(row.boarding)).font(.even(.caption2)).foregroundStyle(Color.darkMute)
                }
            }
            Spacer(minLength: 4)
            if let live = liveTimes(d) {
                HStack(spacing: 3) {
                    Image(systemName: "dot.radiowaves.up.forward").font(.system(size: 9, weight: .bold))
                    Text(live.map { "\(max(0, Int($0.timeIntervalSinceNow / 60))) min" }.joined(separator: " · "))
                        .font(.even(.footnote, .semibold)).monospacedDigit()
                }
                .foregroundStyle(usable ? Color.blueLit : Color.darkMute).lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Live, " + live.map { "\(max(0, Int($0.timeIntervalSinceNow / 60))) minutes" }.joined(separator: ", then "))
            } else {
                Text(times(d.next, now: now)).font(.even(.footnote, .semibold)).monospacedDigit()
                    .foregroundStyle(usable ? Color.white : Color.darkMute).lineLimit(1)
            }
        }
        .opacity(usable ? 1 : 0.55)
        .accessibilityElement(children: .combine)
    }

    private func reason(_ b: TransitData.Boarding) -> String {
        switch b {
        case .ok: ""
        case .steep: "Too steep for the ramp"
        case .platform: "No accessible platform"
        case .closed: "Elevator out"
        }
    }

    /// "4 min · 2:26 PM": the next one counted down when it's soon, then the one after.
    private func times(_ next: [Int], now: Int) -> String {
        guard let first = next.first else { return "None today" }
        let mins = (first - now) / 60
        let head = mins < 1 ? "Now" : mins < 60 ? "\(mins) min" : TransitFormat.clock(first)
        return ([head] + next.dropFirst().map(TransitFormat.clock)).joined(separator: " · ")
    }

    // MARK: pieces, as on the inspect card

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.evenFixed(10, .bold)).tracking(1.2).textCase(.uppercase).foregroundStyle(Color.darkMute)
            Text(value).font(.even(.subheadline, .bold)).monospacedDigit().foregroundStyle(.white).lineLimit(1)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.darkRaised, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }


    private func action(_ letter: String, _ t: String, primary: Bool, _ go: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { go() } } label: {
            HStack(spacing: 8) {
                LetterPin(letter: letter, size: 24, filled: primary ? false : nil)
                Text(t).font(.even(.subheadline, .bold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(10).frame(maxWidth: .infinity)
            .background(primary ? Color.brand : Color.darkRaised, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
