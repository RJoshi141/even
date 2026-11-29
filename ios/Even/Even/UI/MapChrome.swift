import SwiftUI

// What sits on the map: the buttons, the legend, and the card for a tapped spot.

struct MapButtons: View {
    @Binding var legend: Bool
    @Binding var slope: Bool
    var onFit: () -> Void
    var onIntro: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            button("list.bullet", "Legend", on: legend) { legend.toggle() }
            Rectangle().fill(Color.risoInk).frame(height: 2)
            button("square.3.layers.3d", "Slope layer", on: slope) { slope.toggle() }
            Rectangle().fill(Color.risoInk).frame(height: 2)
            button("viewfinder", "Fit on screen", on: false, action: onFit)
            Rectangle().fill(Color.risoInk).frame(height: 2)
            button("questionmark", "How Even works", on: false, action: onIntro)
        }
        .frame(width: 44)
        .fixedSize()
        .brutal(fill: .risoPaper, shadow: 3)
    }

    private func button(_ icon: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .bold))
                .foregroundStyle(on ? Color.white : Color.risoInk)
                .frame(width: 44, height: 44)
                .background(on ? Color.brand : Color.clear)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: on)
    }
}

struct LegendCard: View {
    let profile: Profile
    let mode: Plan.Mode

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if mode == .reach {
                label("Reach")
                row(AnyView(Capsule().fill(Color.risoInk).frame(width: 24, height: 4)), "You can get here", "In the time, within your limits")
                row(AnyView(dots), "Ruled out", "A hill, steps or no curb ramp")
                row(AnyView(disc(.risoInk, .risoPaper)), "Station within reach", "Tap it in the list to route there")
                row(AnyView(disc(.risoPaper, .risoInk)), "Station out of reach", "Needs more time, or a detour")
            } else {
                let limit = Int(min(profile.maxUphill, profile.maxDownhill))
                label("Slope")
                row(AnyView(line(.slopeEasy)), "Easy", "Under 3%")
                row(AnyView(line(.slopeModerate)), "Moderate", "3 to \(limit)%")
                row(AnyView(line(.slopeOver)), "Over your limit", "Over \(limit)%, avoided")
                label("Curbs")
                row(AnyView(CurbMarker(kind: .unknown)), "Not surveyed", "Curb status unknown")
                row(AnyView(CurbMarker(kind: .poorRamp)), "Steep or worn ramp", "Usable with care")
                row(AnyView(CurbMarker(kind: .barrier)), "No curb ramp", "Not passable")
                label("Map")
                row(AnyView(LetterPin(letter: "A", size: 20)), "Start", "Drag it to move")
                row(AnyView(LetterPin(letter: "B", size: 20)), "Destination", "Drag it to move")
                row(AnyView(Rectangle().fill(Color.risoInk).frame(width: 12, height: 12)), "Crossing", "Each step is a stop on the line")
            }
        }
        .padding(14)
        .frame(width: 236, alignment: .leading)
        .brutal(fill: .risoPaper, shadow: 3)
        .environment(\.colorScheme, .light)
    }

    private var dots: some View {
        HStack(spacing: 2) { ForEach(0..<5, id: \.self) { _ in Circle().fill(Color.risoInk).frame(width: 3, height: 3) } }
    }

    private func disc(_ fill: Color, _ stroke: Color) -> some View {
        Circle().fill(fill).frame(width: 14, height: 14).overlay(Circle().stroke(stroke, lineWidth: 2.5))
            .background(Circle().stroke(Color.risoInk, lineWidth: 4))
    }

    private func line(_ c: Color) -> some View { Capsule().fill(c).frame(width: 24, height: 6) }

    private func label(_ t: String) -> some View {
        Text(t).font(.evenFixed(11, .bold)).tracking(1.4).textCase(.uppercase).foregroundStyle(Color.risoInk.opacity(0.6))
            .padding(.top, 4)
    }

    private func row(_ sw: AnyView, _ t: String, _ d: String) -> some View {
        HStack(spacing: 10) {
            sw.frame(width: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(t).font(.even(.footnote, .bold)).foregroundStyle(Color.risoInk)
                Text(d).font(.even(.caption2)).foregroundStyle(Color.risoInk.opacity(0.7))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A spot you tapped: what it's like, and whether to start or end there.
struct InspectCard: View {
    let info: InspectResponse
    let plan: Plan

    private var title: String {
        if !info.found { return "Open spot" }
        if let n = info.name { return n }
        switch info.kind {
        case "crossing": return "Crosswalk"
        case "footway": return "Path"
        case "pedestrian": return "Plaza"
        case "steps": return "Steps"
        case "elevator": return "Elevator"
        default: return "Sidewalk"
        }
    }

    private var curbText: String {
        if info.rampIssue { return "Steep or worn" }
        switch info.curb {
        case "ramp": return "Ramp"
        case "flush": return "Flush"
        case "barrier": return "No ramp"
        default: return "Unverified"
        }
    }

    private var dot: Color {
        if info.access != "both_ways" { return .signRed }
        return (info.grade ?? 0) < 3 ? .slopeEasy : .slopeModerate
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    if info.found && info.name != nil {
                        Text(info.kind == "crossing" ? "Crosswalk" : "Sidewalk")
                            .font(.evenFixed(11, .bold)).tracking(1.4).textCase(.uppercase).foregroundStyle(Color.darkMute)
                    }
                    Text(title).font(.even(.title3, .bold)).foregroundStyle(.white)
                    HStack(spacing: 6) {
                        if info.found { Circle().fill(dot).frame(width: 8, height: 8) }
                        Text(info.found ? (info.verdict ?? "") : "No sidewalk data here. You can still start or end a route here.")
                            .font(.even(.footnote)).foregroundStyle(Color.darkMute)
                    }
                }
                Spacer()
                Button { withAnimation(.snappy) { plan.closeInspect() } } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 32, height: 32).background(Color.darkRaised, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            if info.found {
                HStack(spacing: 8) {
                    fact("Incline", Format.percent(info.grade ?? 0))
                    fact("Length", Format.distance(info.lengthM ?? 0))
                    if info.kind == "crossing" { fact("Curb", curbText) }
                    else if let s = info.surface { fact("Surface", s.replacingOccurrences(of: "_", with: " ").capitalized) }
                }
            }
            HStack(spacing: 8) {
                action("A", "Start here", "Instead of \(plan.origin.name)", primary: false) { plan.useTapped(as: .origin) }
                if plan.mode == .route {
                    action("B", "Go here", "Instead of \(plan.destination.name)", primary: true) { plan.useTapped(as: .destination) }
                }
            }
        }
        .padding(16)
        .background(Color.darkPanel, in: RoundedRectangle(cornerRadius: 14))
        .environment(\.colorScheme, .dark)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.evenFixed(10, .bold)).tracking(1.2).textCase(.uppercase).foregroundStyle(Color.darkMute)
            Text(value).font(.even(.subheadline, .bold)).monospacedDigit().foregroundStyle(.white).lineLimit(1)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.darkRaised, in: RoundedRectangle(cornerRadius: 8))
    }

    private func action(_ letter: String, _ t: String, _ s: String, primary: Bool, _ go: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { go() } } label: {
            HStack(spacing: 8) {
                LetterPin(letter: letter, size: 24, filled: primary ? false : nil)
                VStack(alignment: .leading, spacing: 0) {
                    Text(t).font(.even(.subheadline, .bold))
                    Text(s).font(.even(.caption2)).opacity(0.8).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(10).frame(maxWidth: .infinity)
            .background(primary ? Color.brand : Color.darkRaised, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
