import SwiftUI

/// The one screen: the question on top, the map in the middle, the answer as a sign at the bottom.
/// Details open as a sheet over the map, so the route stays visible while you read.
struct MainView: View {
    @State private var plan = Plan()
    @State private var controller = RisoMapController()
    @State private var editing: Plan.Which?
    @State private var details = false
    @State private var legend = false
    @State private var slope = false
    @State private var topH: CGFloat = 0
    @State private var bottomH: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            ZStack(alignment: .top) {
                MapStage(plan: plan, controller: controller,
                         insets: UIEdgeInsets(top: safe.top + topH + 12, left: 16, bottom: safe.bottom + bottomH + 12, right: 64),
                         slopeLayer: slope)

                VStack(spacing: 10) {
                    JourneyCard(plan: plan, editing: $editing)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topH = $0 }
                    HStack(alignment: .top) {
                        Spacer()
                        VStack(alignment: .trailing, spacing: 10) {
                            MapButtons(legend: $legend.animation(.snappy), slope: $slope) { plan.refit() }
                            if legend {
                                LegendCard(profile: plan.profile, mode: plan.mode)
                                    .transition(.scale(scale: 0.9, anchor: .topTrailing).combined(with: .opacity))
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    bottom
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomH = $0 }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 8)
            }
        }
        .background(Color.riso)
        .task { plan.load() }
        .sheet(item: $editing) { which in
            PlaceSearchView(title: which == .origin ? "From" : "To", allowsCurrentLocation: true) { place in
                plan.move(which, to: place)
            }
        }
        .sheet(isPresented: $details) { DetailsSheet(plan: plan) }
        .onChange(of: plan.mode) { legend = false }
        .animation(.snappy, value: plan.inspected != nil)
        .sensoryFeedback(.impact(weight: .light), trigger: plan.minutes)
        .preferredColorScheme(.light)
    }

    @ViewBuilder private var bottom: some View {
        if let info = plan.inspected {
            InspectCard(info: info, plan: plan)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            WayfindingSign(plan: plan) { details = true }
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

#Preview { MainView() }
