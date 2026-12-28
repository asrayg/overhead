import SwiftUI

struct RootView: View {
    @EnvironmentObject private var settings: SettingsStore
    var body: some View {
        ZStack {
            if settings.current.onboarded { MainView().transition(.opacity) } else { OnboardingView().transition(.opacity) }
        }
        .animation(.easeInOut(duration: 1), value: settings.current.onboarded)
        .frame(minWidth: 940, minHeight: 640)
        .preferredColorScheme(.dark)
    }
}

struct MainView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    @Environment(\.openWindow) private var openWindow
    @State private var isVisible = true

    var body: some View {
        let theme = Theme.of(settings.current.theme)
        HStack(spacing: 0) {
            LiveMap(mapInsets: .init(top: 44, left: 10, bottom: 34, right: 10), fill: 0.9, paused: !isVisible, selectable: true)
                .overlay(alignment: .bottomTrailing) { Attribution(theme: theme).padding(10) }
            Rectangle().fill(theme.line.opacity(0.45)).frame(width: 1)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tracker.placeName.isEmpty ? "Overhead" : tracker.placeName).font(theme.label(15, .semibold)).foregroundColor(theme.text).lineLimit(1)
                        StatusLamp(showsText: true)
                    }
                    Spacer()
                    Button { openWindow(id: WindowID.settings) } label: { Image(systemName: "gearshape").font(.system(size: 15)) }
                        .buttonStyle(.plain).foregroundColor(theme.secondary).help("Settings").accessibilityLabel("Settings")
                }
                FlightPanel().padding(.top, 34)
                Hairline(theme: theme).padding(.vertical, 22)
                ViewThatFits(in: .vertical) {
                    NearbyBoard(limit: 9); NearbyBoard(limit: 6); NearbyBoard(limit: 4); NearbyBoard(limit: 2)
                }
                Spacer(minLength: 12)
                RadiusDial()
            }
            .padding(EdgeInsets(top: 34, leading: 26, bottom: 24, trailing: 26))
            .frame(width: 382)
            .background(theme.panel)
        }
        .background(theme.background)
        .ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { n in
            if let w = n.object as? NSWindow, w.identifier?.rawValue.hasPrefix(WindowID.main) == true { isVisible = w.occlusionState.contains(.visible) }
        }
    }
}

/// adsb.fi requires a visible citation and link; adsb.lol data is ODbL.
struct Attribution: View {
    @EnvironmentObject private var tracker: FlightTracker
    var theme: Theme
    var body: some View {
        if let s = tracker.source, !tracker.isDemo, let url = URL(string: s == "adsb.lol" ? "https://www.adsb.lol" : "https://adsb.fi") {
            Link("Flight data: \(s)", destination: url).font(theme.label(10)).foregroundColor(theme.secondary)
        }
    }
}
