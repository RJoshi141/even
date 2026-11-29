import SwiftUI

/// The question, read like a sentence: FROM · TO (or IN) · AS. Dark, with folder tabs for Route and Reach.
struct JourneyCard: View {
    let plan: Plan
    @Binding var editing: Plan.Which?
    @State private var picking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            tabs
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    row(.origin)
                    divider
                    if plan.mode == .route { row(.destination) } else { minutesRow }
                }
                .overlay(alignment: .trailing) { if plan.mode == .route { swapButton } }
                divider
                asRow
                if picking { presetTiles.transition(.opacity.combined(with: .move(edge: .top))) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(Color.darkPanel, in: UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 14))
        }
        .environment(\.colorScheme, .dark)
        .animation(.snappy(duration: 0.25), value: picking)
        .animation(.snappy(duration: 0.25), value: plan.mode)
    }

    // MARK: tabs

    private var tabs: some View {
        HStack(spacing: 4) {
            tab(.route, "Route", "point.topleft.down.to.point.bottomright.curvepath")
            tab(.reach, "Reach", "circle.dotted.circle")
        }
    }

    private func tab(_ m: Plan.Mode, _ title: String, _ icon: String) -> some View {
        let on = plan.mode == m
        return Button { plan.setMode(m) } label: {
            Label(title, systemImage: icon)
                .font(.even(.subheadline, .bold))
                .foregroundStyle(on ? Color.white : Color.darkMute)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(on ? Color.darkPanel : Color.darkPanel.opacity(0.55),
                            in: UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10))
                .overlay(alignment: .top) { if on { Rectangle().fill(Color.blueLit).frame(height: 3).padding(.horizontal, 10) } }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? [.isSelected, .isHeader] : .isHeader)
    }

    // MARK: rows

    private var divider: some View { Rectangle().fill(Color.darkLine).frame(height: 1) }

    private func key(_ text: String) -> some View {
        Text(text).font(.evenFixed(11, .bold)).tracking(1.4).textCase(.uppercase)
            .foregroundStyle(Color.darkMute).frame(width: 38, alignment: .leading)
    }

    private func row(_ which: Plan.Which) -> some View {
        let place = which == .origin ? plan.origin : plan.destination
        let back = plan.backTo(which)
        return HStack(spacing: 10) {
            Button { editing = which } label: {
                HStack(spacing: 10) {
                    key(which == .origin ? "From" : "To")
                    LetterPin(letter: which == .origin ? "A" : "B", size: 24)
                    Text(place.name).font(.even(.body, .semibold)).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(which == .origin ? "From" : "To") \(place.name). Change")
            if let back {
                Button { withAnimation(.snappy) { plan.goBack(which) } } label: {
                    Image(systemName: "arrow.uturn.backward").font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(.white).frame(width: 30, height: 30)
                        .background(Color.brand, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Move \(which == .origin ? "A" : "B") back to \(back)")
                .transition(.scale.combined(with: .opacity))
            }
            if plan.mode == .route { Color.clear.frame(width: 34) }   // room for the swap button
        }
        .frame(minHeight: 52)
    }

    private var minutesRow: some View {
        HStack(spacing: 10) {
            key("In")
            Button { plan.setMinutes(plan.minutes - 1) } label: { Image(systemName: "minus") }
                .disabled(plan.minutes <= Plan.reachMin)
                .accessibilityLabel("One minute less")
            Text("\(plan.minutes) min").font(.even(.title3, .bold)).monospacedDigit()
                .foregroundStyle(.white).contentTransition(.numericText(value: Double(plan.minutes)))
                .frame(minWidth: 72)
            Button { plan.setMinutes(plan.minutes + 1) } label: { Image(systemName: "plus") }
                .disabled(plan.minutes >= Plan.reachMax)
                .accessibilityLabel("One minute more")
            Spacer()
        }
        .buttonStyle(StepperButton())
        .frame(minHeight: 52)
        .animation(.snappy, value: plan.minutes)
    }

    private var asRow: some View {
        let p = plan.profile
        return Button { picking.toggle() } label: {
            HStack(spacing: 10) {
                key("As")
                MovingPresetIcon(preset: plan.preset, size: 24, active: true).foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 1) {
                    Text(plan.preset.label).font(.even(.body, .semibold)).foregroundStyle(.white)
                    Text("↑\(Int(p.maxUphill))% ↓\(Int(p.maxDownhill))% · \(p.requireRamps ? "ramps at every curb" : "any curb")")
                        .font(.even(.caption)).monospacedDigit().foregroundStyle(Color.darkMute)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.darkMute).rotationEffect(.degrees(picking ? 180 : 0))
            }
            .frame(minHeight: 56).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("As \(plan.preset.label). Change how you get around")
        .accessibilityValue(picking ? "Expanded" : "Collapsed")
    }

    private var presetTiles: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(Preset.allCases) { preset in
                let on = preset == plan.preset
                Button {
                    plan.setPreset(preset)
                    picking = false
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        MovingPresetIcon(preset: preset, size: 28, active: on)
                        Text(preset.shortLabel).font(.even(.subheadline, .bold))
                        Text(preset.blurb).font(.even(.caption2)).foregroundStyle(on ? .white.opacity(0.85) : Color.darkMute)
                            .lineLimit(2).multilineTextAlignment(.leading)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
                    .padding(10)
                    .background(on ? Color.brand : Color.darkRaised, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(preset.label). \(preset.limits)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.bottom, 12)
    }

    private var swapButton: some View {
        Button { withAnimation(.snappy) { plan.swap() } } label: {
            Image(systemName: "arrow.up.arrow.down").font(.system(size: 15, weight: .heavy))
                .foregroundStyle(.white).frame(width: 34, height: 34)
                .background(Color.brand, in: Circle())
                .overlay(Circle().stroke(Color.darkPanel, lineWidth: 3))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Swap start and destination")
    }
}

private struct StepperButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .heavy))
            .foregroundStyle(.white.opacity(enabled ? 1 : 0.3))
            .frame(width: 34, height: 34)
            .background(Color.darkRaised.opacity(configuration.isPressed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 8))
    }
}
