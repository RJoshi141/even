import SwiftUI

// A short tour of the map, the first time it opens after the intro: a soft spotlight on one thing at
// a time, with a card that says what it does. The same steps as the web (web/src/components/Tour.tsx).

enum TourSpot: Hashable { case trip, ring, pin, sign, reach, tools }

struct TourAnchors: PreferenceKey {
    static let defaultValue: [TourSpot: Anchor<CGRect>] = [:]
    static func reduce(value: inout [TourSpot: Anchor<CGRect>], nextValue: () -> [TourSpot: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Marks a view as something the tour can point at.
    func tourTarget(_ spot: TourSpot) -> some View {
        anchorPreference(key: TourAnchors.self, value: .bounds) { [spot: $0] }
    }
}

struct TourStep {
    let spot: TourSpot
    let title: String
    let text: String
    var round = false
}

let tourSteps: [TourStep] = [
    .init(spot: .trip, title: "Your trip",
          text: "Where you're going, and how you get around. Tap it to change either. How you get around sets how steep you can go, and whether every curb needs a ramp."),
    .init(spot: .ring, title: "The ring",
          text: "It frames your trip in full colour and fades out the rest. The rim reads the answer: the time, whether it fits you, and the hills on the way.", round: true),
    .init(spot: .pin, title: "Drag A or B",
          text: "Move either pin and the route redraws as you go. Tap any sidewalk to see its slope and surface, then start or end there.", round: true),
    .init(spot: .sign, title: "The answer",
          text: "Read it like a station sign: which way, how long, and the steepest climb and drop. Tap a number to see what it means, or Details for every step."),
    .init(spot: .reach, title: "Reach",
          text: "Switch to Reach to see everywhere you can get to in a few minutes. Then the number on the ring becomes a dial you can turn."),
    .init(spot: .tools, title: "Map tools",
          text: "The legend, a slope layer that colours every sidewalk by steepness, fit to screen, and the map style: Peach, Auburn, Citrus or Midnight."),
]

struct TourOverlay: View {
    let anchors: [TourSpot: Anchor<CGRect>]
    let proxy: GeometryProxy
    var onDone: () -> Void
    @State private var i = 0
    @State private var cardH: CGFloat = 200

    // only the steps whose target is on screen
    private var live: [TourStep] { tourSteps.filter { anchors[$0.spot] != nil } }

    var body: some View {
        let steps = live
        if steps.isEmpty { Color.clear.onAppear(perform: onDone) } else {
            let step = steps[min(i, steps.count - 1)]
            let r = proxy[anchors[step.spot]!].insetBy(dx: step.round ? -10 : -6, dy: step.round ? -10 : -6)
            let spot = step.round ? CGRect(x: r.midX - max(r.width, r.height) / 2, y: r.midY - max(r.width, r.height) / 2,
                                           width: max(r.width, r.height), height: max(r.width, r.height)) : r
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                // the dim, with a hole where the thing is
                Path { p in
                    p.addRect(CGRect(x: -proxy.safeAreaInsets.leading, y: -proxy.safeAreaInsets.top,
                                     width: size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing,
                                     height: size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom))
                    if step.round { p.addEllipse(in: spot) } else { p.addRoundedRect(in: spot, cornerSize: CGSize(width: 14, height: 14)) }
                }
                .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)
                Group {
                    if step.round { Circle().stroke(Color.brand, lineWidth: 3) } else { RoundedRectangle(cornerRadius: 14).stroke(Color.brand, lineWidth: 3) }
                }
                .frame(width: spot.width, height: spot.height)
                .offset(x: spot.minX, y: spot.minY)
                .allowsHitTesting(false)

                card(step, index: min(i, steps.count - 1), count: steps.count)
                    .frame(width: min(320, size.width - 24))
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardH = $0 }
                    .offset(x: (size.width - min(320, size.width - 24)) / 2, y: cardY(spot, size))
            }
            .animation(.snappy(duration: 0.35), value: i)
        }
    }

    /// below the spotlight if it fits, otherwise above it, otherwise over its middle
    private func cardY(_ spot: CGRect, _ size: CGSize) -> CGFloat {
        if spot.maxY + 14 + cardH < size.height - 8 { return spot.maxY + 14 }
        if spot.minY - 14 - cardH > 8 { return spot.minY - 14 - cardH }
        return max(8, spot.midY - cardH / 2)
    }

    private func card(_ step: TourStep, index: Int, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(index + 1) / \(count)").font(.evenFixed(11, .bold)).tracking(1.2).foregroundStyle(.secondary)
                Spacer()
                Button { onDone() } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .heavy)) }
                    .tint(.ink).accessibilityLabel("Skip the tour")
            }
            Text(step.title).shout(.headline)
            Text(step.text).font(.even(.subheadline)).foregroundStyle(Color.inkSoft).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 5) {
                ForEach(0..<count, id: \.self) { k in
                    Capsule().fill(k == index ? Color.brand : k < index ? Color.ink : Color.hairline)
                        .frame(width: k == index ? 18 : 7, height: 7)
                }
            }
            .padding(.vertical, 4)
            HStack {
                if index > 0 {
                    Button { i = index - 1 } label: { Image(systemName: "arrow.left").font(.system(size: 15, weight: .heavy)).frame(width: 40, height: 40) }
                        .buttonStyle(BrutalButtonStyle(shadow: 2)).tint(.ink).accessibilityLabel("Back")
                } else {
                    Button("Skip") { onDone() }.font(.even(.subheadline, .semibold)).tint(.ink).underline()
                }
                Spacer()
                Button { if index == count - 1 { onDone() } else { i = index + 1 } } label: {
                    HStack(spacing: 6) {
                        Text(index == count - 1 ? "Start planning" : "Next").shout(.subheadline)
                        if index < count - 1 { Image(systemName: "arrow.right").font(.system(size: 13, weight: .heavy)) }
                    }
                    .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 40)
                }
                .buttonStyle(BrutalButtonStyle(fill: .brand, shadow: 2))
            }
        }
        .padding(16)
        .brutal()
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
    }
}
