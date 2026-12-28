import SwiftUI

struct MenuBarLabel: View {
    @ObservedObject var tracker: FlightTracker
    @ObservedObject var settings: SettingsStore
    var body: some View {
        // Always the closest aircraft, whatever is currently featured.
        if let a = tracker.aircraft.first {
            let d = FlightFormatter(units: settings.current.units).distance(tracker.distance(a)).joined
            Image(systemName: "airplane")
            Text("\(tracker.isDemo ? "Demo " : "")\(tracker.title(a))  \(d)").monospacedDigit()
        } else {
            Image(systemName: tracker.status == .offline ? "airplane.circle" : "airplane")
        }
    }
}

struct MenuBarPanel: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    @Environment(\.openWindow) private var openWindow
    @State private var isOpen = false

    var body: some View {
        let theme = Theme.of(settings.current.theme)
        VStack(alignment: .leading, spacing: 14) {
            LiveMap(mapInsets: .init(top: 14, left: 0, bottom: 14, right: 0), fill: 0.9, paused: !isOpen, iconSize: 14, selectable: true)
                .frame(height: 210).clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .topLeading) { StatusLamp(scale: 1, showsText: true).padding(10) }
            FlightPanel(scale: 0.78)
            Hairline(theme: theme)
            NearbyBoard(limit: 4)
            Hairline(theme: theme)
            RadiusDial()
            Toggle("Live wallpaper", isOn: $settings.current.wallpaperEnabled).toggleStyle(.switch).controlSize(.small)
                .font(theme.label(12)).foregroundColor(theme.text).tint(theme.accent)
            if settings.current.wallpaperEnabled {
                Choice(options: WallpaperLayout.allCases, selection: $settings.current.wallpaperLayout, theme: theme) { $0.title }
            }
            Hairline(theme: theme)
            HStack(spacing: 16) {
                Button("Open Overhead") { show(WindowID.main) }.foregroundColor(theme.accent)
                Spacer()
                Button("Settings") { show(WindowID.settings) }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.plain).font(theme.label(12, .medium)).foregroundColor(theme.secondary)
        }
        .padding(16)
        .frame(width: 340)
        .background(theme.background)
        .preferredColorScheme(.dark)
        .onAppear { isOpen = true }
        .onDisappear { isOpen = false }
    }

    private func show(_ id: String) {
        NSApp.setActivationPolicy(.regular)
        openWindow(id: id)
        NSApp.activate(ignoringOtherApps: true)
    }
}
