import SwiftUI

struct WallpaperView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    @EnvironmentObject private var power: PowerMonitor
    @EnvironmentObject private var visibility: WallpaperVisibility
    var insets: EdgeInsets

    var body: some View {
        let theme = Theme.of(settings.current.theme), layout = settings.current.wallpaperLayout
        GeometryReader { g in
            let unit = min(g.size.width / 1440, g.size.height / 900)
            let margin = 44 * unit, panelWidth = 380 * unit
            ZStack(alignment: .bottomLeading) {
                LiveMap(mapInsets: mapInsets(layout, g.size, panelWidth + margin), fill: layout == .scope ? 0.88 : 0.9,
                        paused: !visibility.isVisible || power.isAsleep, iconSize: 20 * unit, masksToScope: layout == .scope,
                        quietWidth: g.size.height > g.size.width ? 0 : insets.leading + panelWidth + margin)
                VStack(alignment: .leading, spacing: 0) {
                    WallClock(theme: theme, scale: unit)
                    SkyCount(theme: theme, scale: unit).padding(.top, 10 * unit)
                    Spacer()
                    if layout == .minimal { MinimalLine(theme: theme, scale: unit) } else {
                        FlightPanel(scale: unit).frame(width: panelWidth, alignment: .leading)
                    }
                }
                .padding(EdgeInsets(top: insets.top + margin, leading: insets.leading + margin,
                                    bottom: insets.bottom + margin, trailing: margin))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(theme.background)
        .animation(.easeInOut(duration: 0.9), value: layout)
        .preferredColorScheme(.dark)
    }

    private func mapInsets(_ layout: WallpaperLayout, _ size: CGSize, _ panel: CGFloat) -> NSEdgeInsets {
        let vertical = 30.0
        switch layout {
        case .minimal: return NSEdgeInsets(top: insets.top + vertical, left: 0, bottom: insets.bottom + vertical, right: 0)
        case .panorama, .scope:
            // A tall display has no room beside the panel, so stack instead.
            if size.height > size.width { return NSEdgeInsets(top: insets.top + 160, left: 0, bottom: size.height * 0.36, right: 0) }
            return NSEdgeInsets(top: insets.top + vertical, left: insets.leading + panel, bottom: insets.bottom + vertical, right: insets.trailing + vertical)
        }
    }
}

private struct WallClock: View {
    var theme: Theme
    var scale: CGFloat
    var body: some View {
        TimelineView(.everyMinute) { t in
            VStack(alignment: .leading, spacing: 2 * scale) {
                Text(t.date, format: .dateTime.hour().minute()).font(theme.readout(64 * scale, .light)).foregroundColor(theme.text)
                Text(t.date, format: .dateTime.weekday(.wide).month(.wide).day()).font(theme.label(15 * scale)).foregroundColor(theme.secondary)
            }
        }
    }
}

private struct SkyCount: View {
    @EnvironmentObject private var tracker: FlightTracker
    @EnvironmentObject private var settings: SettingsStore
    var theme: Theme
    var scale: CGFloat
    var body: some View {
        HStack(spacing: 8 * scale) {
            StatusLamp(scale: scale)
            Text(text).font(theme.label(13 * scale)).foregroundColor(theme.secondary)
        }
    }
    private var text: String {
        let r = FlightFormatter(units: settings.current.units).radius(settings.current.radius).joined
        switch tracker.status {
        case .live, .delayed, .demo: return "\(tracker.aircraft.count) aircraft within \(r)"
        default: return ""
        }
    }
}

private struct MinimalLine: View {
    @EnvironmentObject private var tracker: FlightTracker
    @EnvironmentObject private var settings: SettingsStore
    var theme: Theme
    var scale: CGFloat
    var body: some View {
        if let a = tracker.featured {
            let fmt = FlightFormatter(units: settings.current.units), route = tracker.routes[a.id]
            HStack(spacing: 18 * scale) {
                Text(tracker.title(a)).foregroundColor(theme.accent)
                if let route { Text("\(route.origin.code) → \(route.destination.code)").foregroundColor(theme.text) }
                Text(fmt.altitude(a).joined)
                Text(fmt.distance(tracker.distance(a)).joined)
            }
            .font(theme.readout(15 * scale)).foregroundColor(theme.secondary)
            .id(a.id).transition(.opacity)
            .animation(.easeInOut(duration: 0.8), value: a.id)
        }
    }
}
