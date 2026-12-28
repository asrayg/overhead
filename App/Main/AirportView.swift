import SwiftUI

struct AirportView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    @EnvironmentObject private var explorer: Explorer
    var icao: String

    var body: some View {
        let theme = Theme.of(settings.current.theme), fmt = FlightFormatter(units: settings.current.units)
        if let a = ReferenceData.shared.airports.first(where: { $0.icao == icao }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(a.code).font(theme.readout(48, .semibold)).foregroundColor(theme.text)
                        Text(a.name).font(theme.label(16, .medium)).foregroundColor(theme.accent).fixedSize(horizontal: false, vertical: true)
                        Text([a.city, a.icao].compactMap { $0 }.joined(separator: ", ")).font(theme.label(13)).foregroundColor(theme.secondary)
                        Button("Show on map") { explorer.camera = .init(center: a.coordinate, radius: 8_000) }
                            .buttonStyle(.plain).font(theme.label(13, .medium)).foregroundColor(theme.accent).padding(.top, 4)
                    }
                    Group2("Field", theme) {
                        if let e = AviationReference.shared.elevations[a.icao] { Fact("Elevation", fmt.height(e).joined, theme) }
                        if let home = tracker.center { Fact("From you", "\(fmt.distance(home.distance(to: a.coordinate)).joined) \(Coordinate.compass(home.bearing(to: a.coordinate)))", theme) }
                    }
                    weather(theme, fmt)
                    runways(a, theme, fmt)
                    traffic("Arriving", tracker.aircraft.filter { explorer.route(for: $0)?.destination.icao == a.icao }, theme, fmt)
                    traffic("Departed", tracker.aircraft.filter { explorer.route(for: $0)?.origin.icao == a.icao }, theme, fmt)
                }
                .padding(EdgeInsets(top: 4, leading: 26, bottom: 30, trailing: 26))
            }
        }
    }

    @ViewBuilder private func weather(_ theme: Theme, _ fmt: FlightFormatter) -> some View {
        Group2("Weather", theme) {
            switch explorer.weather {
            case .loading: Text("Loading weather").font(theme.label(13)).foregroundColor(theme.secondary)
            case .none: Text("This airport doesn't publish weather reports").font(theme.label(13)).foregroundColor(theme.secondary)
            case .failed: Text("Weather can't be reached right now").font(theme.label(13)).foregroundColor(theme.secondary)
            case .ready(let w):
                if let c = w.category {
                    HStack(spacing: 7) { Circle().fill(Self.colour(c)).frame(width: 8, height: 8); Text(Self.meaning(c)).font(theme.label(13, .medium)).foregroundColor(theme.text) }
                }
                Fact("Wind", wind(w), theme)
                if let v = w.visibility { Fact("Visibility", "\(v) mi", theme) }
                Fact("Ceiling", w.ceilingFeet.map { fmt.height($0).joined } ?? "None", theme)
                if let t = w.temperature { Fact("Temperature", fmt.temperature(t) + (w.dewPoint.map { ", dew point \(fmt.temperature($0))" } ?? ""), theme) }
                if let p = w.pressure { Fact("Altimeter", String(format: "%.2f inHg, %.0f hPa", p * 0.02953, p), theme) }
                Fact("Observed", w.observed.formatted(date: .omitted, time: .shortened), theme)
                Text(w.raw).font(theme.readout(11, .regular)).foregroundColor(theme.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                if let f = w.forecast { Text(f).font(theme.readout(11, .regular)).foregroundColor(theme.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                Link("Aviation Weather Center", destination: URL(string: "https://aviationweather.gov")!).font(theme.label(11)).foregroundColor(theme.secondary)
            }
        }
    }

    private func wind(_ w: AirportWeather) -> String {
        guard let kt = w.windKnots, kt > 0 else { return "Calm" }
        let gust = w.gustKnots.map { ", gusting \(Int($0))" } ?? ""
        return (w.windDirection.map { String(format: "%03.0f° at ", $0) } ?? "Variable at ") + "\(Int(kt)) kt" + gust
    }

    @ViewBuilder private func runways(_ a: Airport, _ theme: Theme, _ fmt: FlightFormatter) -> some View {
        if let list = AviationReference.shared.runways[a.icao], !list.isEmpty {
            Group2("Runways", theme) {
                ForEach(list.sorted { $0.lengthFeet > $1.lengthFeet }, id: \.self) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        Fact("\(r.low) / \(r.high)", fmt.height(r.lengthFeet).joined + (r.surface.map { ", \($0.lowercased())" } ?? ""), theme)
                        if case .ready(let w) = explorer.weather, let f = w.favoured(r) {
                            Text("Wind favours \(f.end): \(Int(f.head.rounded())) kt head, \(Int(f.cross.rounded())) kt cross").font(theme.label(11)).foregroundColor(theme.secondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func traffic(_ title: String, _ list: [Aircraft], _ theme: Theme, _ fmt: FlightFormatter) -> some View {
        if !list.isEmpty {
            Group2(title, theme) {
                ForEach(list) { a in
                    Button { explorer.select(a) } label: { Fact(tracker.title(a), "\(a.typeCode ?? "")  \(fmt.altitude(a).joined)", theme).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            }
        }
    }

    /// The colours pilots already know; always shown beside the words.
    private static func colour(_ c: String) -> Color {
        switch c { case "VFR": return Color(rgb: 0x54C27A); case "MVFR": return Color(rgb: 0x4CA6FF); case "IFR": return Theme.alarm; default: return Color(rgb: 0xE07BE0) }
    }
    private static func meaning(_ c: String) -> String {
        switch c {
        case "VFR": return "VFR, good visibility"
        case "MVFR": return "Marginal VFR"
        case "IFR": return "IFR, low cloud or poor visibility"
        case "LIFR": return "Low IFR, very low cloud or visibility"
        default: return c
        }
    }
}
