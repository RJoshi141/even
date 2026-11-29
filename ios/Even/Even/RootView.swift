import SwiftUI

/// Start pages on first launch, the map after that.
struct RootView: View {
    @AppStorage("onboarded") private var onboarded = false

    var body: some View {
        Group {
            if onboarded {
                MainView()
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                Onboarding { withAnimation(.smooth(duration: 0.6)) { onboarded = true } }
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            }
        }
        .font(.even(.body))
        .tint(Color.brand)
    }
}

#Preview {
    RootView()
}
