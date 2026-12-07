import SwiftUI

// Transit on screen: a line bullet, a one-line hint on the sign, and every option in Details.

extension Color {
    /// "#RRGGBB" from the GTFS feeds.
    init(gtfs hex: String) {
        let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")), radix: 16) ?? 0x666666   // Muni pads with a space
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

enum TransitFormat {
    /// Seconds after midnight as a clock time, "1:42 PM".
    static func clock(_ secs: Int) -> String {
        let start = Calendar.current.startOfDay(for: .now)
        return start.addingTimeInterval(Double(secs)).formatted(date: .omitted, time: .shortened)
    }

    static func minutes(_ secs: Double) -> String { "\(max(1, Int((secs / 60).rounded()))) min" }
}

/// The line's own bullet: "24", "N", BART's colored pill.
struct LineBadge: View {
    let line: TransitData.Line
    var size: CGFloat = 26

    var body: some View {
        let label = line.agency == 1 ? "BART" : line.short
        Text(label)
            .font(.evenFixed(size * 0.46, .heavy))
            .foregroundStyle(Color(gtfs: line.text))
            .padding(.horizontal, label.count > 2 ? 7 : 0)
            .frame(minWidth: size, minHeight: size)
            .background(Color(gtfs: line.color), in: label.count > 2 ? AnyShape(Capsule()) : AnyShape(Circle()))
            .accessibilityLabel(line.agency == 1 ? "BART" : "Muni \(line.short)")
    }
}

/// Under the route on the sign: the best transit option, one tap to see it in full.
struct TransitHint: View {
    let journey: TransitJourney
    var elevatorOut = false    // a station on it has an elevator out
    let onTap: () -> Void      // shows the trip on the map

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Text("Or ride").font(.even(.caption, .bold)).textCase(.uppercase).tracking(1).foregroundStyle(Color.darkMute)
                ForEach(Array(journey.rides.enumerated()), id: \.offset) { _, r in LineBadge(line: r.line, size: 24) }
                Text("\(journey.minutes) min").font(.even(.subheadline, .bold)).monospacedDigit().foregroundStyle(.white)
                Text("· leave \(TransitFormat.clock(journey.departs))").font(.even(.caption, .semibold)).foregroundStyle(Color.darkMute)
                Spacer(minLength: 0)
                if elevatorOut { ElevatorBadge().scaleEffect(1.5).padding(.trailing, 4) }
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .heavy)).foregroundStyle(Color.darkMute)
            }
            .padding(.horizontal, 10).frame(height: 40)
            .background(Color.darkRaised, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Or ride \(journey.rides.map { $0.line.agency == 1 ? "BART" : "Muni \($0.line.short)" }.joined(separator: " then ")), \(journey.minutes) minutes\(elevatorOut ? ", elevator out on the way" : ""). Show it on the map")
    }
}

/// In Details: every transit option, leg by leg.
struct TransitSection: View {
    let plan: Plan
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Or take transit").font(.even(.headline)).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("tap one to see it on the map").font(.even(.caption)).foregroundStyle(Color.darkMute)
            }
            ForEach(Array(plan.transit.enumerated()), id: \.element.id) { i, j in
                Button {
                    plan.choose(plan.chosen == i ? nil : i)
                    if plan.chosen != nil { dismiss() }
                } label: { card(j, on: plan.chosen == i) }
                .buttonStyle(.plain)
                .accessibilityHint(plan.chosen == i ? "Back to the walking route" : "Show this trip on the map")
                .accessibilityAddTraits(plan.chosen == i ? .isSelected : [])
            }
            if plan.chosen != nil {
                Button { plan.choose(nil) } label: {
                    Label("Show the walking route", systemImage: "arrow.uturn.backward")
                        .font(.even(.footnote, .bold)).foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            Text("Accessible stops only: any bus stop that isn't too steep for a ramp, Muni Metro's accessible platforms, and BART.")
                .font(.even(.caption)).foregroundStyle(Color.darkMute)
            elevatorNote
            Text("Scheduled times. Muni data reproduced with permission granted by the City and County of San Francisco.")
                .font(.even(.caption2)).foregroundStyle(Color.darkMute)
        }
    }

    /// Live elevators, quietly: only the stations a trip uses get the loud banner (in its card above).
    @ViewBuilder private var elevatorNote: some View {
        let checked = [plan.elevators?.checked, plan.muniElevators?.checked].compactMap { $0 }.max()
        if let checked {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                ElevatorGlyph(size: 12).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                Text("Elevators checked live at \(checked.formatted(date: .omitted, time: .shortened)). Trips skip stations where one is out\(plan.elevatorLines.isEmpty ? "" : " (\(plan.elevatorLines.count) right now)").")
            }
            .font(.even(.caption)).foregroundStyle(Color.darkMute)
            .accessibilityElement(children: .combine)
        }
    }

    /// On a trip that rides BART: are its elevators known to work right now?
    @ViewBuilder private func elevatorBadge(_ j: TransitJourney) -> some View {
        if j.usesBART {
            if let e = plan.elevators {
                Label { Text("Elevators at these BART stations are working · live, \(e.checked.formatted(date: .omitted, time: .shortened))") }
                      icon: { ElevatorGlyph(size: 14) }
                    .font(.even(.caption, .semibold)).foregroundStyle(Color(hex: 0x22A559))
            } else if plan.elevatorCheckFailed {
                Label("Couldn't check BART's elevators just now", systemImage: "wifi.slash")
                    .font(.even(.caption, .semibold)).foregroundStyle(Color.darkMute)
            }
        }
    }

    private func card(_ j: TransitJourney, on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(Array(j.rides.enumerated()), id: \.offset) { i, r in
                    if i > 0 { Image(systemName: "chevron.right").font(.system(size: 10, weight: .heavy)).foregroundStyle(Color.darkMute).accessibilityHidden(true) }
                    LineBadge(line: r.line)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(j.minutes) min").font(.even(.title3, .bold)).monospacedDigit().foregroundStyle(.white)
                    Text("\(TransitFormat.clock(j.departs)) – \(TransitFormat.clock(j.arrives))")
                        .font(.even(.caption, .semibold)).monospacedDigit().foregroundStyle(Color.darkMute)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(j.legs.enumerated()), id: \.offset) { i, leg in legRow(leg, last: i == j.legs.count - 1) }
            }
            let warn = plan.elevatorWarnings(j)
            if !warn.isEmpty {
                ElevatorBanner(level: .out, title: "Elevator out on this trip", lines: warn, note: "Use another entrance", compact: true)
            }
            elevatorBadge(j)
        }
        .padding(14)
        .background(Color.darkRaised, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            if on { RoundedRectangle(cornerRadius: 12).stroke(Color.brand, lineWidth: 2.5) }
        }
        .overlay(alignment: .topLeading) {
            if on {
                Text("ON THE MAP").font(.evenFixed(9, .heavy)).tracking(1).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Color.brand, in: Capsule())
                    .offset(x: 12, y: -8)
            }
        }
    }

    @ViewBuilder private func legRow(_ leg: TransitJourney.Leg, last: Bool) -> some View {
        switch leg {
        case let .walk(to, seconds, route):
            row(icon: AnyView(MovingPresetIcon(preset: plan.preset, size: 16, active: false).foregroundStyle(.white)
                    .frame(width: 26, height: 26).background(Color.darkPanel, in: Circle())),
                title: "\(plan.preset.verb.capitalized) \(TransitFormat.minutes(seconds)) to \(to)",
                lines: (route?.steps ?? []).filter { $0.maneuver != "arrive" }.prefix(4).map(\.instruction),
                last: last)
        case let .ride(line, headsign, board, alight, departs, arrives, stops, every, _):
            row(icon: AnyView(LineBadge(line: line)),
                title: "\(line.agency == 1 ? line.long : "\(line.short) \(line.long)") toward \(headsign)",
                lines: ["Board at \(board) · \(TransitFormat.clock(departs))" + (every.map { " · every \($0) min" } ?? ""),
                        "Ride \(stops) \(stops == 1 ? "stop" : "stops"), get off at \(alight) · \(TransitFormat.clock(arrives))"],
                last: last)
        }
    }

    private func row(icon: AnyView, title: String, lines: [String], last: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                icon
                if !last { Rectangle().fill(Color.darkLine).frame(width: 2).frame(maxHeight: .infinity) }
            }
            .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.even(.subheadline, .bold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                ForEach(lines, id: \.self) { Text($0).font(.even(.caption)).foregroundStyle(Color.darkMute) }
            }
            .padding(.bottom, last ? 0 : 14)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
