import SwiftUI

// Small shared pieces: A and B, the wordmark, curb markers, and the animated mobility icons.

extension Color {
    static let riso = Color(Riso.orange)
    static let risoPaper = Color(Riso.paper)
    static let risoInk = Color(Riso.ink)
    static let darkPanel = Color(red: 21 / 255, green: 18 / 255, blue: 15 / 255)
    static let darkRaised = Color(red: 35 / 255, green: 32 / 255, blue: 28 / 255)
    static let darkLine = Color.white.opacity(0.14)
    static let darkMute = Color(red: 170 / 255, green: 165 / 255, blue: 156 / 255)
    static let blueLit = Color(red: 124 / 255, green: 157 / 255, blue: 1)      // the brand blue, readable on black
    static let signRed = Color(red: 217 / 255, green: 52 / 255, blue: 43 / 255)
}

/// A or B. B is the blue one, like on the map.
struct LetterPin: View {
    let letter: String
    var size: CGFloat = 30
    var filled: Bool? = nil
    var big = false

    var body: some View {
        let blue = filled ?? (letter == "B")
        Text(letter)
            .font(.evenFixed(size * 0.48, .bold))
            .foregroundStyle(blue ? Color.white : Color.ink)
            .frame(width: size, height: size)
            .background(blue ? Color.brand : Color.white, in: Circle())
            .overlay(Circle().stroke(Color.ink, lineWidth: big ? 2.5 : 1.5))
            .background(Circle().fill(Color.ink).offset(x: big ? 3 : 0, y: big ? 3 : 0))
            .accessibilityHidden(true)
    }
}

struct Wordmark: View {
    var size: CGFloat = 24
    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: size * 0.06) {
            Text("even").font(.evenFixed(size, .bold)).tracking(-size * 0.04)
            Rectangle().fill(Color.brand).frame(width: size * 0.24, height: size * 0.24).padding(.bottom, size * 0.14)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Even")
    }
}

struct CurbMarker: View {
    enum Kind { case unknown, poorRamp, barrier }
    let kind: Kind

    var body: some View {
        Text(kind == .unknown ? "?" : kind == .poorRamp ? "!" : "×")
            .font(.evenFixed(11, .bold))
            .foregroundStyle(kind == .poorRamp ? Color.ink : Color.white)
            .frame(width: 18, height: 18)
            .background(kind == .unknown ? Color(hex: 0x6B7280) : kind == .poorRamp ? Color.sun : Color.risoInk)
            .overlay(Rectangle().stroke(Color.ink, lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}

/// How someone gets around, moving the way they move: wheels turn, a walker steps, a stroller bounces.
/// It plays when picked (`active` turns true).
struct MovingPresetIcon: View {
    let preset: Preset
    var size: CGFloat = 22
    var active = false
    @State private var trigger = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        icon
            .onChange(of: active) { _, on in if on { trigger += 1 } }
            .onAppear { if active { trigger += 1 } }
    }

    @ViewBuilder private var icon: some View {
        if preset == .walker {
            // our own cane glyph: a step-and-tap rock
            PresetIcon(preset: preset, size: size)
                .phaseAnimator(reduceMotion ? [0.0] : [0, -9, 7, 0], trigger: trigger) { v, a in
                    v.rotationEffect(.degrees(a), anchor: .bottom)
                } animation: { _ in .easeInOut(duration: 0.22) }
        } else {
            Image(systemName: preset.symbol)
                .font(.system(size: size * 0.85, weight: .medium))
                .frame(width: size, height: size)
                .symbolEffect(.wiggle.forward.byLayer, options: .repeat(2), value: reduceMotion ? 0 : trigger)
                .accessibilityHidden(true)
        }
    }
}
