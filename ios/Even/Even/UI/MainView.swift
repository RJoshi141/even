import SwiftUI

/// The one screen: the question on top, the map in the middle, the answer as a sign at the bottom.
/// Details open as a sheet over the map, so the route stays visible while you read.
struct MainView: View {
    @State private var plan = Plan()
    @State private var controller = RisoMapController()
    @State private var editing: Plan.Which?
    @State private var expanded = false
    @State private var profileMenu = false
    @AppStorage("onboarded") private var onboarded = true
    @State private var details = false
    @State private var panel: MapPanel?
    @AppStorage("stopsLayer") private var stops = true
    @AppStorage("parkingLayer") private var parking = false
    @State private var topH: CGFloat = 0
    @State private var bottomH: CGFloat = 0
    @AppStorage("look") private var look: MapLook = .peach
    @AppStorage("toured") private var toured = false
    @State private var touring = false

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            ZStack(alignment: .top) {
                MapStage(plan: plan, controller: controller,
                         insets: UIEdgeInsets(top: safe.top + topH + 12, left: 16, bottom: safe.bottom + bottomH + 12, right: 64),
                         slopeLayer: false, stopsLayer: stops, parkingLayer: parking)     // slope layer button removed; MapStage still supports it

                VStack(spacing: 10) {
                    JourneyCard(plan: plan, editing: $editing, expanded: $expanded, profileMenu: $profileMenu)
                        .tourTarget(.trip)
                        .accessibilitySortPriority(3)       // VoiceOver: the question, the answer, the tools, then the map
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !expanded { topH = $0 } }
                    // map buttons down the right edge; the legend opens beside them
                    HStack(alignment: .top, spacing: 10) {
                        Spacer(minLength: 0)
                        Group {
                            switch panel {
                            case .legend: LegendCard(profile: plan.profile, mode: plan.mode)
                            case .style: StyleCard(look: $look)
                            case .help:
                                HelpCard(onTour: { panel = nil; expanded = false; withAnimation(.snappy) { touring = true } },
                                         onIntro: { panel = nil; withAnimation(.smooth(duration: 0.6)) { onboarded = false } })
                            case nil: EmptyView()
                            }
                        }
                        .id(panel)
                        .transition(.scale(scale: 0.9, anchor: .topTrailing).combined(with: .opacity))
                        MapButtons(panel: $panel.animation(.snappy), stops: $stops, parking: $parking, onFit: { plan.refit() })
                            .tourTarget(.tools)
                    }
                    .accessibilitySortPriority(1)
                    .opacity(expanded ? 0 : 1)
                    .allowsHitTesting(!expanded)
                    Spacer(minLength: 0)
                    bottom
                        .tourTarget(.sign)
                        .accessibilitySortPriority(2)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomH = $0 }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 8)

                // how you get around, dropped down from the card's icon, over everything
                if profileMenu {
                    Color.black.opacity(0.001).ignoresSafeArea()      // a tap anywhere else closes it
                        .onTapGesture { withAnimation(.snappy(duration: 0.2)) { profileMenu = false } }
                        .accessibilityHidden(true)
                    ProfileMenu(plan: plan) { withAnimation(.snappy(duration: 0.2)) { profileMenu = false } }
                        .accessibilityAddTraits(.isModal)
                        .accessibilityAction(.escape) { withAnimation(.snappy(duration: 0.2)) { profileMenu = false } }
                        .padding(.top, 62)
                        .padding(.trailing, 14)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .transition(.scale(scale: 0.92, anchor: .topTrailing).combined(with: .opacity))
                }
            }
            .overlayPreferenceValue(TourAnchors.self) { anchors in
                if touring {
                    TourOverlay(anchors: anchors, proxy: geo) { withAnimation(.snappy) { touring = false }; toured = true }
                        .transition(.opacity)
                        .accessibilityAddTraits(.isModal)
                }
            }
        }
        .background(Color(look.bg))
        .task {
            plan.load()
            // the tour, once, the first time the map opens; after the map and ring have drawn
            if !toured {
                try? await Task.sleep(for: .seconds(1.6))
                withAnimation(.snappy) { touring = true }
            }
        }
        .onAppear { controller.setLook(look) }
        .onChange(of: look) { controller.setLook(look); controller.camera.n &+= 1 }
        .sheet(item: $editing) { which in
            PlaceSearchView(title: which == .origin ? "From" : "To", allowsCurrentLocation: true) { place in
                plan.move(which, to: place)
            }
        }
        .sheet(isPresented: $details) { DetailsSheet(plan: plan) }
        .onChange(of: plan.mode) { if panel == .legend { panel = nil }; profileMenu = false }
        .onChange(of: parking) { if parking { plan.showNearestParking() } else { plan.closeParking() } }
        .onChange(of: spoken) { if !spoken.isEmpty { AccessibilityNotification.Announcement(spoken).post() } }
        .onChange(of: plan.tapped == nil) { expanded = false }
        .onChange(of: editing == nil) { if editing == nil { expanded = false } }
        .animation(.snappy, value: plan.inspected != nil)
        .animation(.snappy, value: plan.stop?.mark.id)
        .animation(.snappy, value: plan.parking?.spot.id)
        .sensoryFeedback(.impact(weight: .light), trigger: plan.minutes)
        .preferredColorScheme(.light)
    }

    /// What VoiceOver says when the route changes, since the map can't be seen: "Route, 50 min, gets close".
    private var spoken: String {
        guard plan.mode == .route else { return "" }
        if let j = plan.chosenJourney { return "Transit, \(j.minutes) minutes, leave \(TransitFormat.clock(j.departs))" }
        guard let r = plan.route else { return plan.routeError ?? "" }
        let fit = !r.reachesDestination ? "gets close" : r.fitsProfile ? "fits you" : "over your limits"
        return "Route to \(plan.destination.name), \(Format.duration(r.summary.durationS)), \(fit)"
    }

    @ViewBuilder private var bottom: some View {
        if let info = plan.parking {
            ParkingCard(info: info, plan: plan)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let info = plan.stop {
            StopCard(info: info, plan: plan)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let info = plan.inspected {
            InspectCard(info: info, plan: plan)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            WayfindingSign(plan: plan) { details = true }
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

#Preview { MainView() }
