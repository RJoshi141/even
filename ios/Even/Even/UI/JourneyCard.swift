import SwiftUI

/// The question, read like a sentence: FROM · TO (or IN) · AS.
/// On the map it folds down to one line so the map gets the room; tap it to change anything.
struct JourneyCard: View {
    let plan: Plan
    @Binding var editing: Plan.Which?
    @Binding var expanded: Bool
    @State private var picking = false
    @Namespace private var ns

    var body: some View {
        VStack(spacing: 0) {
            header
            if expanded {
                VStack(spacing: 0) {
                    divider.padding(.top, 8)
                    VStack(spacing: 0) {
                        row(.origin)
                        divider
                        if plan.mode == .route { row(.destination) } else { minutesRow }
                    }
                    .overlay(alignment: .trailing) { if plan.mode == .route { swapButton } }
                    divider
                    asRow
                    if picking { presetStrip.transition(.opacity.combined(with: .move(edge: .top))) }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                summary.transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.darkPanel, in: RoundedRectangle(cornerRadius: 18))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .environment(\.colorScheme, .dark)
        .animation(.snappy(duration: 0.28), value: expanded)
        .animation(.snappy(duration: 0.25), value: picking)
        .animation(.snappy(duration: 0.25), value: plan.mode)
        .onChange(of: expanded) { if !expanded { picking = false } }
    }

    // MARK: top line: the mode switch, and fold or how you get around

    private var header: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                segment(.route, "Route", "point.topleft.down.to.point.bottomright.curvepath")
                segment(.reach, "Reach", "circle.dotted.circle")
            }
            .padding(3)
            .background(Color.darkRaised, in: Capsule())
            .tourTarget(.reach)
            Spacer(minLength: 0)
            if expanded {
                Button { expanded = false } label: {
                    Image(systemName: "chevron.up").font(.system(size: 14, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 36, height: 36).background(Color.darkRaised, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Done")
            } else {
                Button { picking = true; expanded = true } label: {
                    MovingPresetIcon(preset: plan.preset, size: 22, active: true).foregroundStyle(.white)
                        .frame(width: 36, height: 36).background(Color.darkRaised, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("As \(plan.preset.label). Change how you get around")
            }
        }
    }

    private func segment(_ m: Plan.Mode, _ title: String, _ icon: String) -> some View {
        let on = plan.mode == m
        return Button { plan.setMode(m) } label: {
            Label(title, systemImage: icon)
                .font(.even(.footnote, .bold))
                .foregroundStyle(on ? Color.white : Color.darkMute)
                .padding(.horizontal, 12).frame(height: 30)
                .background {
                    if on { Capsule().fill(Color.brand).matchedGeometryEffect(id: "seg", in: ns) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: folded: the whole question on one line

    private var summary: some View {
        Button { expanded = true } label: {
            HStack(spacing: 8) {
                LetterPin(letter: "A", size: 22)
                Text(plan.origin.name).lineLimit(1).layoutPriority(1)
                if plan.mode == .route {
                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .heavy)).foregroundStyle(Color.darkMute)
                    LetterPin(letter: "B", size: 22)
                    Text(plan.destination.name).lineLimit(1).layoutPriority(1)
                } else {
                    Text("· \(plan.minutes) min").foregroundStyle(Color.blueLit).monospacedDigit().fixedSize()
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .heavy)).foregroundStyle(Color.darkMute)
            }
            .font(.even(.subheadline, .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .padding(.top, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(plan.mode == .route
                            ? "From \(plan.origin.name) to \(plan.destination.name), as \(plan.preset.label). Change"
                            : "From \(plan.origin.name), \(plan.minutes) minutes, as \(plan.preset.label). Change")
    }

    // MARK: open: every part of the question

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
            if plan.mode == .route { Spacer().frame(width: 34, height: 1) }   // room for the swap button
        }
        .frame(height: 46)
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
        .frame(height: 46)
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
            .frame(height: 50).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("As \(plan.preset.label). Change how you get around")
        .accessibilityValue(picking ? "Expanded" : "Collapsed")
    }

    /// four small tiles in one row, so picking doesn't push the map off screen
    private var presetStrip: some View {
        HStack(spacing: 6) {
            ForEach(Preset.allCases) { preset in
                let on = preset == plan.preset
                Button {
                    plan.setPreset(preset)
                    picking = false
                } label: {
                    VStack(spacing: 5) {
                        MovingPresetIcon(preset: preset, size: 24, active: on)
                        Text(preset.shortLabel).font(.even(.caption2, .bold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .background(on ? Color.brand : Color.darkRaised, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(preset.label). \(preset.limits)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.bottom, 4)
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
