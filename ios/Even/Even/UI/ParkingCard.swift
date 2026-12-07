import SwiftUI

/// A blue zone: where it is, the curb you'd get out onto, how long from there to B, and the others nearby.
struct ParkingCard: View {
    let info: ParkingInfo
    let plan: Plan
    @AccessibilityFocusState private var titleFocused: Bool

    private var open: ParkingInfo.Option? { info.open }
    private var others: [ParkingInfo.Option] { info.options.filter { $0.id != info.spot.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ParkingMark(size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.spot.title).font(.even(.title3, .bold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityLabel("Blue zone, \(info.spot.title)\(info.spot.van ? ", van accessible" : "")")
                        .accessibilityFocused($titleFocused)
                    Text(info.spot.subtitle).font(.even(.footnote)).foregroundStyle(Color.darkMute)
                }
                Spacer(minLength: 4)
                Button { withAnimation(.snappy) { plan.closeParking() } } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 32, height: 32).background(Color.darkRaised, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            if let o = open {
                HStack(spacing: 8) {
                    fact(AnyView(SlopeGlyph(way: .up, size: 16)), curb(o), spoken: "Curb sidewalk slope \(curb(o))",
                         tone: tone(o.curbGrade))
                    fact(AnyView(MovingPresetIcon(preset: plan.preset, size: 18)), time(o),
                         spoken: o.seconds == nil ? "No way to \(info.target) within your limits" : "\(time(o)) to \(info.target)",
                         tone: o.seconds == nil ? .signRed : .white)
                    if info.spot.van {
                        fact(AnyView(Image(systemName: "car.side.fill").font(.system(size: 13, weight: .bold))), "Van",
                             spoken: "Van accessible", tone: .white)
                    }
                }
            }

            if !others.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Also near \(info.target)").font(.evenFixed(11, .bold)).tracking(1.4).textCase(.uppercase)
                        .foregroundStyle(Color.darkMute).padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(others) { o in row(o) }
                }
            }

            Button { withAnimation(.snappy) { plan.startFromParking() } } label: {
                HStack(spacing: 8) {
                    LetterPin(letter: "A", size: 24)
                    Text("Park here, route from it").font(.even(.subheadline, .bold))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white)
                .padding(10).frame(maxWidth: .infinity)
                .background(Color.brand, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)

            Text("Needs a disabled placard or plate. SFMTA sign data, may be out of date.")
                .font(.even(.caption2)).foregroundStyle(Color.darkMute)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(Color.darkPanel, in: RoundedRectangle(cornerRadius: 14))
        .environment(\.colorScheme, .dark)
        .onAppear { titleFocused = true }
        .onChange(of: info.spot.id) { titleFocused = true }
    }

    private func curb(_ o: ParkingInfo.Option) -> String { o.curbGrade.map { Format.percent($0) } ?? "–" }
    private func time(_ o: ParkingInfo.Option) -> String { o.seconds.map { TransitFormat.minutes($0) } ?? "No way" }

    /// green when flat enough to unload easily, amber up to 5%, red past it
    private func tone(_ g: Double?) -> Color {
        guard let g else { return .white }
        return g < 3 ? .slopeEasy : g <= 5 ? Color(hex: 0xE0A100) : .signRed
    }

    private func fact(_ icon: AnyView, _ value: String, spoken: String, tone: Color) -> some View {
        HStack(spacing: 6) {
            icon.foregroundStyle(Color.darkMute).frame(width: 20)
            Text(value).font(.even(.subheadline, .bold)).monospacedDigit().foregroundStyle(tone).lineLimit(1)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.darkRaised, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private func row(_ o: ParkingInfo.Option) -> some View {
        Button {
            withAnimation(.snappy) { plan.openParking(o.spot) }
        } label: {
            HStack(spacing: 10) {
                ParkingMark(size: 16)
                Text(o.spot.title).font(.even(.subheadline, .semibold)).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    SlopeGlyph(way: .up, size: 11).foregroundStyle(Color.darkMute)
                    Text(curb(o)).foregroundStyle(tone(o.curbGrade))
                }
                .font(.even(.footnote, .semibold)).monospacedDigit()
                Text(time(o)).font(.even(.footnote, .bold)).monospacedDigit()
                    .foregroundStyle(o.seconds == nil ? Color.signRed : .white)
                    .frame(minWidth: 48, alignment: .trailing)
            }
            .frame(height: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(o.spot.title), curb slope \(curb(o)), \(o.seconds == nil ? "no way within your limits" : "\(time(o)) to \(info.target)")")
        .accessibilityHint("Show this blue zone")
        .accessibilityAddTraits(.isButton)
    }
}
