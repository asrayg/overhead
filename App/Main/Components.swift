import SwiftUI

struct Hairline: View {
    var theme: Theme
    var body: some View { Rectangle().fill(theme.line.opacity(0.45)).frame(height: 1) }
}

/// The map with everything that moves on it.
struct LiveMap: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    @EnvironmentObject private var power: PowerMonitor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var mapInsets: NSEdgeInsets
    var fill: CGFloat
    var paused = false
    var iconSize: CGFloat = 18
    var masksToScope = false
    var selectable = false
    /// Width on the left where text sits; the map recedes there.
    var quietWidth: CGFloat = 0

    var body: some View {
        let theme = Theme.of(settings.current.theme)
        let calm = reduceMotion || power.shouldSave(settings.current.powerSaving)
        GeometryReader { g in
            if let center = tracker.center {
                let projection = MapProjection(center: center, radius: settings.current.radius.metres, size: g.size, insets: mapInsets, fill: fill)
                ZStack {
                    BaseMapView(projection: projection, theme: theme)
                        .mask { if masksToScope { Circle().frame(width: projection.radiusPoints * 2, height: projection.radiusPoints * 2)
                            .position(projection.focus) } else if quietWidth > 0 {
                                let edge = min(1, quietWidth / max(1, g.size.width))
                                LinearGradient(stops: [.init(color: .black.opacity(0.14), location: 0), .init(color: .black.opacity(0.14), location: edge * 0.85),
                                                       .init(color: .black, location: min(1, edge * 1.3))], startPoint: .leading, endPoint: .trailing)
                            } else { Rectangle() } }
                    TimelineView(.animation(minimumInterval: calm ? 1 : 1.0 / 20, paused: paused)) { t in
                        Canvas { ctx, _ in
                            painter(projection, theme, calm).draw(&ctx, at: t.date)
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { tap in
                    let now = Date()
                    let near = tracker.aircraft.map { ($0.id, projection.point(tracker.displayPosition($0, now))) }
                        .map { ($0.0, hypot($0.1.x - tap.location.x, $0.1.y - tap.location.y)) }.min { $0.1 < $1.1 }
                    if let near, near.1 < 26 { tracker.feature(near.0) }
                }, including: selectable ? .all : .none)
            } else {
                theme.background
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Map of \(tracker.aircraft.count) nearby aircraft")
    }

    private func painter(_ p: MapProjection, _ theme: Theme, _ calm: Bool) -> SkyPainter {
        SkyPainter(projection: p, theme: theme, units: settings.current.units, aircraft: tracker.aircraft, featuredID: tracker.featuredID,
                   route: tracker.featuredID.flatMap { tracker.routes[$0] }, trails: tracker.trails, airports: tracker.airports,
                   titles: tracker.titles, locate: tracker.displayPosition, showsSweep: theme.id == .radar && !calm, iconSize: iconSize)
    }
}

/// The honest little light: live, delayed, offline or sample.
struct StatusLamp: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    var scale: CGFloat = 1
    var showsText = false
    var body: some View {
        let theme = Theme.of(settings.current.theme)
        HStack(spacing: 6 * scale) {
            Circle().fill(color(theme)).frame(width: 6 * scale, height: 6 * scale)
            if showsText || ![.live, .connecting].contains(tracker.status) {
                Text(text).font(theme.label(12 * scale, .medium)).foregroundColor(color(theme))
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(text)
    }
    private var text: String {
        switch tracker.status {
        case .needsLocation: return "Location needed"
        case .connecting: return "Connecting"
        case .live: return "Live"
        case .delayed: return "Signal delayed"
        case .offline: return "No connection"
        case .demo: return "Demonstration, sample aircraft"
        }
    }
    private func color(_ t: Theme) -> Color {
        switch tracker.status {
        case .live: return t.id == .departure ? Color(rgb: 0x8FCB8A) : t.accent
        case .connecting: return t.secondary
        case .demo, .delayed, .needsLocation: return Color(rgb: 0xFFB52E)
        case .offline: return Color(rgb: 0xFF6B5E)
        }
    }
}

/// Hairline segmented control.
struct Choice<T: Hashable>: View {
    var options: [T]
    @Binding var selection: T
    var theme: Theme
    var title: (T) -> String
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { o in
                let on = o == selection
                Button { selection = o } label: {
                    Text(title(o)).font(theme.readout(12, on ? .semibold : .regular)).foregroundColor(on ? theme.accent : theme.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 7)
                        .overlay(alignment: .bottom) { Rectangle().fill(on ? theme.accent : theme.line.opacity(0.45)).frame(height: on ? 2 : 1) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct RadiusDial: View {
    @EnvironmentObject private var settings: SettingsStore
    var body: some View {
        let fmt = FlightFormatter(units: settings.current.units)
        Choice(options: TrackingRadius.allCases, selection: $settings.current.radius, theme: .of(settings.current.theme)) { fmt.radius($0).joined }
            .accessibilityLabel("Tracking radius")
    }
}

/// Split-flap lettering for the Departure theme.
struct SplitFlap: View {
    var text: String
    var length: Int
    var size: CGFloat
    var theme: Theme
    var body: some View {
        let cells = Array(text.uppercased().prefix(length).padding(toLength: max(length, 1), withPad: " ", startingAt: 0))
        HStack(spacing: size * 0.07) {
            ForEach(cells.indices, id: \.self) { i in FlapCell(target: cells[i], delay: Double(i) * 0.05, size: size, theme: theme) }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(text)
    }
}

private struct FlapCell: View {
    var target: Character
    var delay: Double
    var size: CGFloat
    var theme: Theme
    @State private var shown: Character = " "
    @State private var tilt = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let drum = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")

    var body: some View {
        Text(String(shown)).font(theme.readout(size, .semibold)).foregroundColor(theme.text)
            .frame(width: size * 0.82, height: size * 1.36)
            .rotation3DEffect(.degrees(tilt), axis: (1, 0, 0), perspective: 0.4)
            .background(RoundedRectangle(cornerRadius: size * 0.09).fill(Color(rgb: 0x1E1E1C)))
            .overlay(Rectangle().fill(theme.background).frame(height: max(1, size * 0.035)))
            .task(id: target) {
                guard shown != target else { return }
                if !reduceMotion {
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1e9))
                    for _ in 0..<5 {
                        if Task.isCancelled { return }
                        tilt = 55
                        shown = Self.drum.randomElement()!
                        withAnimation(.easeOut(duration: 0.06)) { tilt = 0 }
                        try? await Task.sleep(nanoseconds: 65_000_000)
                    }
                }
                if !Task.isCancelled { shown = target; tilt = 0 }
            }
    }
}
