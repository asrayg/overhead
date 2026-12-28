import SwiftUI

/// The featured aircraft. Shared by the main window, wallpaper and menu bar at different scales.
struct FlightPanel: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    var scale: CGFloat = 1

    var body: some View {
        let theme = Theme.of(settings.current.theme)
        ZStack(alignment: .topLeading) {
            if let a = tracker.featured {
                // The Departure board keeps its cells and flips them; other themes cross-fade.
                content(a, theme).id(theme.id == .departure ? "board" : a.id).transition(.opacity)
            } else {
                EmptySky(scale: scale).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.7), value: tracker.featuredID)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func content(_ a: Aircraft, _ theme: Theme) -> some View {
        let fmt = FlightFormatter(units: settings.current.units), title = tracker.title(a), route = tracker.routes[a.id]
        return VStack(alignment: .leading, spacing: 0) {
            Text(tracker.airline(a) ?? (a.callsign == nil ? "No callsign broadcast" : "Operator unavailable"))
                .font(theme.label(15 * scale, .medium)).foregroundColor(theme.accent).lineLimit(1)
            Group {
                if theme.id == .departure {
                    SplitFlap(text: title, length: max(7, title.count), size: 38 * scale, theme: theme)
                } else {
                    Text(title).font(theme.readout(52 * scale, theme.id == .radar ? .medium : .semibold)).foregroundColor(theme.text)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .padding(.top, 6 * scale)
            HStack(spacing: 10 * scale) {
                Text(a.modelName ?? "Aircraft type unavailable").foregroundColor(theme.text.opacity(0.85))
                if let r = a.registration, r != title { Text(r).font(theme.readout(13 * scale, .regular)).foregroundColor(theme.secondary) }
            }
            .font(theme.label(14 * scale)).lineLimit(1).padding(.top, 8 * scale)

            Group {
                if route == nil && tracker.routesPending.contains(a.id) {
                    Text("Looking up route").font(theme.label(13 * scale)).foregroundColor(theme.secondary)
                } else {
                    RouteLine(route: route, position: a.coordinate, theme: theme, codeSize: 32 * scale)
                }
            }
            .frame(height: 58 * scale, alignment: .leading).padding(.top, 20 * scale)

            Grid(alignment: .leading, horizontalSpacing: 26 * scale, verticalSpacing: 16 * scale) {
                GridRow {
                    Reading("ALTITUDE", fmt.altitude(a), theme, size: 20 * scale)
                    Reading("SPEED", fmt.speed(a), theme, size: 20 * scale)
                    Reading("HEADING", fmt.heading(a), theme, size: 20 * scale)
                }
                GridRow {
                    Reading("DISTANCE", fmt.distance(tracker.distance(a)), theme, size: 20 * scale)
                    Reading("CLIMB", fmt.verticalRate(a), theme, size: 20 * scale)
                    Reading("CALLSIGN", a.callsign.map { Measure(value: $0) } ?? .unavailable, theme, size: 20 * scale)
                }
            }
            .padding(.top, 18 * scale)
        }
    }
}

struct EmptySky: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    var scale: CGFloat
    var body: some View {
        let theme = Theme.of(settings.current.theme), text = message
        VStack(alignment: .leading, spacing: 8 * scale) {
            Text(text.0).font(theme.label(26 * scale, .medium)).foregroundColor(theme.text)
            Text(text.1).font(theme.label(14 * scale)).foregroundColor(theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 120 * scale, alignment: .topLeading)
    }
    private var message: (String, String) {
        let r = FlightFormatter(units: settings.current.units).radius(settings.current.radius).joined
        switch tracker.status {
        case .needsLocation: return ("Where are you?", "Allow location access or choose a place in Settings.")
        case .connecting: return ("Listening", "Waiting for the first positions to come in.")
        case .offline: return ("No signal", "Flight data can't be reached. Overhead will keep trying.")
        default: return ("Clear skies", "Nothing is flying within \(r) right now. Try a wider radius.")
        }
    }
}

struct NearbyBoard: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    var limit: Int
    var body: some View {
        let theme = Theme.of(settings.current.theme), fmt = FlightFormatter(units: settings.current.units)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Nearby").font(theme.label(12, .medium))
                Spacer()
                Text("\(tracker.aircraft.count)").font(theme.readout(12))
            }
            .foregroundColor(theme.secondary).padding(.bottom, 6)
            ForEach(tracker.aircraft.prefix(limit)) { a in
                let on = a.id == tracker.featuredID
                Button { tracker.feature(a.id) } label: {
                    HStack(spacing: 10) {
                        AircraftIcon(kind: a.silhouette, heading: a.track ?? 0, size: 13).foregroundColor(on ? theme.accent : theme.secondary)
                        Text(tracker.title(a)).foregroundColor(on ? theme.accent : theme.text).frame(width: 78, alignment: .leading)
                        Text(tracker.routes[a.id].map { "\($0.origin.code)–\($0.destination.code)" } ?? a.typeCode ?? "")
                            .foregroundColor(theme.secondary)
                        Spacer(minLength: 4)
                        Text(fmt.distance(tracker.distance(a)).joined).foregroundColor(on ? theme.accent : theme.text)
                    }
                    .font(theme.readout(12, .regular)).lineLimit(1).padding(.vertical, 6).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
