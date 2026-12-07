import SwiftUI
import UIKit

// What sits on the map: the buttons, the legend, and the card for a tapped spot.

/// The cards that open beside the map buttons; one at a time.
enum MapPanel: Hashable { case legend, style, help }

struct MapButtons: View {
    @Binding var panel: MapPanel?
    @Binding var stops: Bool
    @Binding var parking: Bool
    var onFit: () -> Void
    @AppStorage("toolsFolded") private var folded = false      // remembered between launches

    var body: some View {
        VStack(spacing: 0) {
            if folded {
                // one button: open the tools again
                button("ellipsis", "Show map tools", on: false) { setFolded(false) }
            } else {
                Group {
                    toggle(.legend, "list.bullet", "Legend")
                    divider
                    button("bus", "Bus stops", on: stops) { stops.toggle() }
                    divider
                    button("parkingsign", "Blue zone parking", on: parking) { parking.toggle() }
                    divider
                    button("viewfinder", "Fit on screen", on: false, action: onFit)
                    divider
                    toggle(.style, "paintpalette", "Map style")
                    divider
                    toggle(.help, "questionmark", "How Even works")
                    divider
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
                foldButton
            }
        }
        .frame(width: 44)
        .fixedSize()
        .brutal(fill: .risoPaper, shadow: 3)
        .animation(.snappy(duration: 0.25), value: folded)
    }

    /// a short chevron row at the bottom: fold the tools away so the map has the room
    private var foldButton: some View {
        Button { setFolded(true) } label: {
            Image(systemName: "chevron.up").font(.system(size: 12, weight: .heavy))
                .foregroundStyle(Color.risoInk)
                .frame(width: 44, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hide map tools")
    }

    private func setFolded(_ f: Bool) {
        if f { panel = nil }      // nothing open beside tools you can't see
        folded = f
    }

    private var divider: some View { Rectangle().fill(Color.risoInk).frame(height: 2) }

    private func toggle(_ p: MapPanel, _ name: String, _ label: String) -> some View {
        button(name, label, on: panel == p) { panel = panel == p ? nil : p }
    }

    private func icon(_ name: String, on: Bool) -> some View {
        Image(systemName: name).font(.system(size: 17, weight: .bold))
            .foregroundStyle(on ? Color.white : Color.risoInk)
            .frame(width: 44, height: 44)
            .background(on ? Color.brand : Color.clear)
            .contentShape(Rectangle())
    }

    private func button(_ name: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon(name, on: on)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: on)
    }
}

/// A card beside the map buttons, in the legend's frame.
private struct ChromeCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.evenFixed(11, .bold)).tracking(1.4).textCase(.uppercase)
                .foregroundStyle(Color.risoInk.opacity(0.6)).padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(14)
        .frame(width: 236, alignment: .leading)
        .brutal(fill: .risoPaper, shadow: 3)
        .environment(\.colorScheme, .light)
    }
}

/// Map style: a swatch for each palette, the current one ticked.
struct StyleCard: View {
    @Binding var look: MapLook

    var body: some View {
        ChromeCard(title: "Map style") {
            ForEach(MapLook.allCases) { l in
                Button { look = l } label: {
                    HStack(spacing: 10) {
                        Image(uiImage: swatch(l)).frame(width: 26).accessibilityHidden(true)
                        Text(l.name).font(.even(.footnote, .bold)).foregroundStyle(Color.risoInk)
                        Spacer(minLength: 0)
                        if look == l {
                            Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy))
                                .foregroundStyle(Color.brand)
                        }
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(look == l ? .isSelected : [])
                .sensoryFeedback(.selection, trigger: look == l)
            }
        }
    }
}

/// How Even works: the tour, or the intro again.
struct HelpCard: View {
    var onTour: () -> Void
    var onIntro: () -> Void

    var body: some View {
        ChromeCard(title: "How Even works") {
            row("hand.point.up.left", "Take the tour", "What each part of the map does", onTour)
            row("sparkles", "Replay the intro", "The welcome screens and your limits", onIntro)
        }
    }

    private func row(_ icon: String, _ t: String, _ d: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.risoInk).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(t).font(.even(.footnote, .bold)).foregroundStyle(Color.risoInk)
                    Text(d).font(.even(.caption2)).foregroundStyle(Color.risoInk.opacity(0.7))
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                row(AnyView(stopSwatch), "Bus stop or station", "Zoom in to see them, tap one for details")
                row(AnyView(CurbMarker(kind: .ramp)), "Curb ramp", "Around a stop you've tapped")
                row(AnyView(ElevatorBadge().scaleEffect(1.4)), "Elevator out", "Amber: use another entrance. Red: closed to you")
                row(AnyView(ParkingMark(size: 16)), "Blue zone", "Disabled parking, tap for the way from it")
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

    private var stopSwatch: some View {
        Image(systemName: "bus.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.risoInk)
            .frame(width: 16, height: 16).background(Color.risoPaper)
            .overlay(Rectangle().stroke(Color.risoInk, lineWidth: 1.5))
            .background(Rectangle().fill(Color.risoInk).offset(x: 2, y: 2))
    }

    private func disc(_ fill: Color, _ stroke: Color) -> some View {
        Circle().fill(fill).frame(width: 14, height: 14).overlay(Circle().stroke(stroke, lineWidth: 2.5))
            .background(Circle().stroke(Color.risoInk, lineWidth: 4))
    }

    private func line(_ c: Color) -> some View { Capsule().fill(c).frame(width: 24, height: 6) }

    private func label(_ t: String) -> some View {
        Text(t).font(.evenFixed(11, .bold)).tracking(1.4).textCase(.uppercase).foregroundStyle(Color.risoInk.opacity(0.6))
            .padding(.top, 4)
            .accessibilityAddTraits(.isHeader)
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
    @AccessibilityFocusState private var titleFocused: Bool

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
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($titleFocused)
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
        .onAppear { titleFocused = true }
        .onChange(of: info.point.lat) { titleFocused = true }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.evenFixed(10, .bold)).tracking(1.2).textCase(.uppercase).foregroundStyle(Color.darkMute)
            Text(value).font(.even(.subheadline, .bold)).monospacedDigit().foregroundStyle(.white).lineLimit(1)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.darkRaised, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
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

/// A tiny round map in a style's own colours: the ground, four buildings and a street.
func swatch(_ look: MapLook) -> UIImage {
    let p = look.palette
    let size = CGSize(width: 26, height: 26)
    let img = UIGraphicsImageRenderer(size: size).image { r in
        let c = r.cgContext
        c.addEllipse(in: CGRect(x: 1, y: 1, width: 24, height: 24)); c.clip()
        c.setFillColor(UIColor(hex: p.bg).cgColor); c.fill(CGRect(origin: .zero, size: size))
        let blocks = [CGRect(x: 2, y: 3, width: 9, height: 8), CGRect(x: 15, y: 2, width: 9, height: 9),
                      CGRect(x: 3, y: 15, width: 8, height: 9), CGRect(x: 15, y: 15, width: 9, height: 8)]
        for (i, b) in blocks.enumerated() {
            c.setFillColor(UIColor(hex: p.buildings[i % p.buildings.count]).cgColor); c.fill(b)
        }
        c.setFillColor(UIColor(hex: p.street).cgColor)
        c.fill(CGRect(x: 0, y: 12, width: 26, height: 2.2)); c.fill(CGRect(x: 12, y: 0, width: 2.2, height: 26))
        c.resetClip()
        c.setStrokeColor(UIColor(hex: 0x15120F).cgColor); c.setLineWidth(1.6)
        c.strokeEllipse(in: CGRect(x: 1, y: 1, width: 24, height: 24))
    }
    return img.withRenderingMode(.alwaysOriginal)
}
