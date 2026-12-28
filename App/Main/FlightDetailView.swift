import Charts
import SwiftUI

/// Everything known about one aircraft.
struct FlightDetailView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    @EnvironmentObject private var explorer: Explorer
    @EnvironmentObject private var logbook: Logbook

    var body: some View {
        let theme = Theme.of(settings.current.theme)
        if let a = explorer.selected {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header(a, theme)
                    photo(theme)
                    route(a, theme)
                    LookUp(aircraft: a, theme: theme)
                    history(a, theme)
                    flightDeck(a, theme)
                    air(a, theme)
                    airframe(a, theme)
                    signal(a, theme)
                    links(a, theme)
                }
                .padding(EdgeInsets(top: 4, leading: 26, bottom: 30, trailing: 26))
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Out of range").font(theme.label(24, .medium)).foregroundColor(theme.text)
                Text("Receivers aren't picking this aircraft up any more.").font(theme.label(14)).foregroundColor(theme.secondary)
            }
            .padding(26)
        }
    }

    private var fmt: FlightFormatter { FlightFormatter(units: settings.current.units) }

    private func header(_ a: Aircraft, _ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let e = a.emergencyDescription { Label(e, systemImage: "exclamationmark.triangle.fill").font(theme.label(13, .semibold)).foregroundColor(Theme.alarm) }
            if explorer.lostContact { Text("Contact lost, showing the last known position").font(theme.label(12)).foregroundColor(Theme.caution) }
            Text(tracker.airline(a) ?? (a.isMilitary ? "Military" : "Operator unavailable")).font(theme.label(15, .medium)).foregroundColor(theme.accent)
            Text(tracker.title(a)).font(theme.readout(42, .semibold)).foregroundColor(theme.text).lineLimit(1).minimumScaleFactor(0.5).textSelection(.enabled)
            Text(a.modelName ?? "Aircraft type unavailable").font(theme.label(15)).foregroundColor(theme.text.opacity(0.85))
            if let c = a.callsign, let spoken = Telephony.spoken(c) { Text("On the radio: “\(spoken)”").font(theme.label(13)).foregroundColor(theme.secondary) }
            WatchButton(aircraft: a, theme: theme).padding(.top, 6)
        }
    }

    @ViewBuilder private func photo(_ theme: Theme) -> some View {
        if case .ready(let p) = explorer.photo {
            VStack(alignment: .leading, spacing: 6) {
                AsyncImage(url: p.image) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { theme.background }
                }
                .frame(height: 200).frame(maxWidth: .infinity).clipped()
                Link("Photo by \(p.photographer), airport-data.com", destination: p.page).font(theme.label(11)).foregroundColor(theme.secondary)
            }
        }
    }

    @ViewBuilder private func route(_ a: Aircraft, _ theme: Theme) -> some View {
        let route = explorer.route(for: a)
        VStack(alignment: .leading, spacing: 12) {
            RouteLine(route: route, position: a.coordinate, theme: theme, codeSize: 32)
            if let r = route {
                let left = a.coordinate.distance(to: r.destination.coordinate), total = r.origin.coordinate.distance(to: r.destination.coordinate)
                VStack(spacing: 7) {
                    Fact("Distance to go", "\(fmt.distance(left).joined) of \(fmt.distance(total).joined)", theme)
                    if let kt = a.groundSpeedKnots, kt > 100 {
                        Fact("Arrival at this speed", Date().addingTimeInterval(left / (kt * Units.metresPerSecondPerKnot)).formatted(date: .omitted, time: .shortened) + ", estimated", theme)
                    }
                }
                HStack(spacing: 18) {
                    Button("Show whole route") { explorer.showWholeRoute() }
                    Button(r.origin.code) { explorer.select(r.origin, bringIntoView: true) }.help(r.origin.name)
                    Button(r.destination.code) { explorer.select(r.destination, bringIntoView: true) }.help(r.destination.name)
                }
                .buttonStyle(.plain).font(theme.label(13, .medium)).foregroundColor(theme.accent)
            }
            if case .ready(let t) = explorer.trace, let from = t.departure, let when = t.departureTime {
                Fact("Took off", "\(from.code) at \(when.formatted(date: .omitted, time: .shortened))", theme)
            }
        }
    }

    @ViewBuilder private func history(_ a: Aircraft, _ theme: Theme) -> some View {
        switch explorer.trace {
        case .loading: Text("Loading flight history").font(theme.label(13)).foregroundColor(theme.secondary)
        case .ready(let t): FlightHistory(trace: t.extended(with: a), units: settings.current.units, theme: theme)
        case .none, .failed: Text("Flight history unavailable").font(theme.label(13)).foregroundColor(theme.secondary)
        }
    }

    private func flightDeck(_ a: Aircraft, _ theme: Theme) -> some View {
        Group2("Flight deck", theme) {
            Fact("Altitude", fmt.altitude(a).joined, theme)
            if let s = a.selectedAltitude {
                let gap = s - (a.altitudeFeet ?? s), rate = a.verticalRate ?? 0
                Fact("Autopilot altitude", fmt.height(s).joined + (gap > 300 && rate > 200 ? ", climbing to it" : gap < -300 && rate < -200 ? ", descending to it" : ""), theme)
            }
            if let g = a.geometricAltitude { Fact("GPS altitude", fmt.height(g).joined, theme) }
            Fact("Climb rate", fmt.verticalRate(a).joined, theme)
            Fact("Ground speed", "\(fmt.speed(a).joined)" + (settings.current.units == .aviation ? "" : a.groundSpeedKnots.map { ", \(Int($0)) kt" } ?? ""), theme)
            if let v = a.indicatedAirspeed { Fact("Indicated airspeed", "\(Int(v)) kt", theme) }
            if let v = a.trueAirspeed { Fact("True airspeed", "\(Int(v)) kt", theme) }
            if let v = a.mach { Fact("Mach", String(format: "%.3f", v), theme) }
            Fact("Track", fmt.heading(a).joined, theme)
            if let v = a.heading { Fact("Nose heading", String(format: "%03d°", Int(v.rounded()) % 360), theme) }
            if let v = a.selectedHeading { Fact("Autopilot heading", String(format: "%03d°", Int(v.rounded()) % 360), theme) }
            if let v = a.roll, abs(v) >= 1 { Fact("Bank", "\(Int(abs(v).rounded()))° \(v < 0 ? "left" : "right")", theme) }
            if let v = a.altimeterSetting { Fact("Altimeter", String(format: "%.2f inHg, %.0f hPa", v * 0.02953, v), theme) }
            if let m = a.autopilotModes { Fact("Modes", m.map { $0.uppercased() == "AUTOPILOT" ? "Autopilot" : $0.uppercased() }.joined(separator: ", "), theme) }
        }
    }

    @ViewBuilder private func air(_ a: Aircraft, _ theme: Theme) -> some View {
        if a.windSpeed != nil || a.outsideTemperature != nil {
            Group2("Air outside", theme) {
                if let speed = a.windSpeed, let from = a.windDirection {
                    Fact("Wind", String(format: "%03.0f° at %.0f kt", from, speed), theme)
                    if let track = a.track {
                        let tail = -speed * cos((from - track).radians)
                        Fact(tail >= 0 ? "Tailwind" : "Headwind", "\(Int(abs(tail).rounded())) kt", theme)
                    }
                }
                if let t = a.outsideTemperature { Fact("Temperature", fmt.temperature(t), theme) }
            }
        }
    }

    private func airframe(_ a: Aircraft, _ theme: Theme) -> some View {
        let info = a.typeCode.flatMap { AviationReference.shared.types[$0] }
        return Group2("Aircraft", theme) {
            Fact("Registration", a.registration ?? "Unavailable", theme)
            if let t = a.typeCode { Fact("Type code", t, theme) }
            if let e = info?.engines { Fact("Engines", e, theme) }
            if let w = info?.wake { Fact("Wake category", w, theme) }
            if let y = a.year, let n = Int(y) {
                let age = Calendar.current.component(.year, from: Date()) - n
                Fact("Built", age > 0 ? "\(y), \(age) \(age == 1 ? "year" : "years") old" : y, theme)
            }
            if let o = a.publicOwner { Fact("Registered owner", o, theme) }
            if a.isMilitary { Fact("Operator", "Military", theme) }
            Fact("Transponder address", a.id.hasPrefix("demo-") ? "Sample" : a.id.uppercased() + (a.usesPrivacyAddress ? ", private" : ""), theme)
            if let e = logbook.entries[a.id] {
                Fact("In your logbook", e.visits == 1 ? "First visit" : "\(e.visits) visits since \(e.firstSeen.formatted(date: .abbreviated, time: .omitted))", theme)
            }
        }
    }

    private func signal(_ a: Aircraft, _ theme: Theme) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            Group2("Signal", theme) {
                if let s = a.squawk { Fact("Squawk", s + (Squawk.meaning(s).map { ", \($0.lowercased())" } ?? ""), theme) }
                if let s = a.sourceDescription { Fact("Source", s, theme) }
                Fact("Position measured", "\(max(0, Int(t.date.timeIntervalSince(a.positionDate)))) s ago", theme)
                Fact("Coordinates", String(format: "%.4f, %.4f", a.coordinate.latitude, a.coordinate.longitude), theme)
                if let s = a.signal { Fact("Strength", String(format: "%.1f dBFS", s), theme) }
            }
        }
    }

    @ViewBuilder private func links(_ a: Aircraft, _ theme: Theme) -> some View {
        if !a.id.hasPrefix("demo-") {
            HStack(spacing: 18) {
                if Edition.isOpenData {
                    Link("Open on adsb.lol", destination: URL(string: "https://adsb.lol/?icao=\(a.id.filter { $0.isHexDigit })")!)
                } else {
                    Link("Open on adsb.fi", destination: URL(string: "https://globe.adsb.fi/?icao=\(a.id.filter { $0.isHexDigit })")!)
                }
                if Edition.isOpenData, let r = a.registration, r.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) {
                    Link("Photos", destination: URL(string: "https://airport-data.com/aircraft/\(r).html")!)
                }
                if let c = a.callsign, c.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
                    Link("FlightAware", destination: URL(string: "https://www.flightaware.com/live/flight/\(c)")!)
                }
            }
            .font(theme.label(13, .medium)).foregroundColor(theme.accent)
        }
    }
}

/// A titled run of facts.
struct Group2<Content: View>: View {
    var title: String
    var theme: Theme
    var content: Content
    init(_ title: String, _ theme: Theme, @ViewBuilder content: () -> Content) { self.title = title; self.theme = theme; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(theme.label(15, .semibold)).foregroundColor(theme.text).padding(.bottom, 2)
            content
        }
    }
}

struct Fact: View {
    var name: String
    var value: String
    var theme: Theme
    init(_ name: String, _ value: String, _ theme: Theme) { self.name = name; self.value = value; self.theme = theme }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name).font(theme.label(13)).foregroundColor(theme.secondary)
            Spacer(minLength: 8)
            Text(value).font(theme.readout(12.5)).foregroundColor(value == "—" ? theme.secondary : theme.text).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct WatchButton: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var alerts: AlertCenter
    var aircraft: Aircraft
    var theme: Theme
    var body: some View {
        if let key = aircraft.registration?.uppercased() ?? (aircraft.id.hasPrefix("demo-") ? nil : aircraft.id.uppercased()) {
            let on = settings.current.watchlist.contains(key)
            Button {
                if on { settings.current.watchlist.removeAll { $0 == key } } else {
                    settings.current.watchlist.append(key)
                    settings.current.alertWatched = true
                    alerts.requestPermission()
                }
            } label: { Label(on ? "Watching" : "Alert me when it's back", systemImage: on ? "bell.fill" : "bell").font(theme.label(13, .medium)) }
            .buttonStyle(.plain).foregroundColor(theme.accent)
        }
    }
}

/// "Look south-east, 34° up": the part you can use from a window.
private struct LookUp: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    var aircraft: Aircraft
    var theme: Theme
    private static let names = ["N": "north", "NE": "northeast", "E": "east", "SE": "southeast", "S": "south", "SW": "southwest", "W": "west", "NW": "northwest"]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            let here = tracker.displayPosition(aircraft, t.date)
            if let home = tracker.center, let s = SkyGeometry.sighting(of: aircraft, at: here, from: home), s.elevation > 0 {
                let fmt = FlightFormatter(units: settings.current.units)
                HStack(spacing: 18) {
                    dome(s).frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Look \(Self.names[Coordinate.compass(s.azimuth)] ?? ""), \(Int(s.elevation.rounded()))° up").font(theme.label(16, .semibold)).foregroundColor(theme.text)
                        Text("\(fmt.distance(s.slantMetres).joined) from you in a straight line").font(theme.label(13)).foregroundColor(theme.secondary)
                        if let c = SkyGeometry.closestApproach(of: aircraft, at: here, to: home) {
                            Text("Closest in \(c.seconds < 90 ? "\(Int(c.seconds)) s" : "\(Int((c.seconds / 60).rounded())) min"), \(fmt.distance(c.metres).joined) away").font(theme.label(13)).foregroundColor(theme.accent)
                        } else if aircraft.track != nil { Text("Moving away").font(theme.label(13)).foregroundColor(theme.secondary) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The sky as a dome seen from below: rim is the horizon, centre is straight up.
    private func dome(_ s: SkyGeometry.Sighting) -> some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2), r = size.width / 2 - 9
            for k in [1.0, 2.0 / 3, 1.0 / 3] {
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r * k, y: c.y - r * k, width: 2 * r * k, height: 2 * r * k)), with: .color(theme.line.opacity(k == 1 ? 1 : 0.5)), lineWidth: 1)
            }
            ctx.draw(Text("N").font(theme.readout(9)).foregroundColor(theme.secondary), at: CGPoint(x: c.x, y: 4))
            let k = r * (90 - s.elevation) / 90, a: Double = (s.azimuth - 90).radians
            let p = CGPoint(x: c.x + k * CGFloat(Foundation.cos(a)), y: c.y + k * CGFloat(Foundation.sin(a)))
            var line = Path(); line.move(to: c); line.addLine(to: p)
            ctx.stroke(line, with: .color(theme.accent.opacity(0.5)), lineWidth: 1)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)), with: .color(theme.accent))
        }
    }
}

private extension FlightTrace {
    /// Adds the live position, which is newer than the downloaded history.
    func extended(with a: Aircraft) -> FlightTrace {
        guard let last = points.last, a.positionDate > last.date else { return self }
        var t = self
        t.points.append(TracePoint(date: a.positionDate, coordinate: a.coordinate, altitudeFeet: a.altitudeFeet, onGround: a.onGround, groundSpeedKnots: a.groundSpeedKnots))
        return t
    }
}

/// Altitude and speed as two charts sharing a time axis; one scale each.
private struct FlightHistory: View {
    var trace: FlightTrace
    var units: UnitSystem
    var theme: Theme
    @State private var hovered: Date?

    var body: some View {
        let metric = units == .metric
        VStack(alignment: .leading, spacing: 14) {
            chart("Altitude", metric ? "m" : "ft", trace.points.compactMap { p in
                p.onGround ? (p.date, 0) : p.altitudeFeet.map { (p.date, Double($0) * (metric ? Units.metresPerFoot : 1)) }
            }, filled: true)
            chart("Ground speed", metric ? "km/h" : units == .aviation ? "kt" : "mph", trace.points.compactMap { p in
                p.groundSpeedKnots.map { (p.date, $0 * (metric ? 1.852 : units == .aviation ? 1 : 1.150779)) }
            }, filled: false)
        }
    }

    @ViewBuilder private func chart(_ name: String, _ unit: String, _ data: [(Date, Double)], filled: Bool) -> some View {
        if data.count > 1 {
            let pick = hovered.flatMap { h in data.min { abs($0.0.timeIntervalSince(h)) < abs($1.0.timeIntervalSince(h)) } }
            // Inset from both ends so labels never run off the edge, and shared so the two charts line up.
            let start = data[0].0, span = data[data.count - 1].0.timeIntervalSince(start)
            let ticks = [0.12, 0.47, 0.82].map { start.addingTimeInterval(span * $0) }
            let shown = pick ?? data[data.count - 1]
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(name).font(theme.label(13, .medium)).foregroundColor(theme.text)
                    Spacer()
                    Text("\(shown.1.formatted(.number.precision(.fractionLength(0)))) \(unit)").font(theme.readout(12)).foregroundColor(theme.text)
                    Text(pick == nil ? "now" : shown.0.formatted(date: .omitted, time: .shortened)).font(theme.readout(11, .regular)).foregroundColor(theme.secondary)
                }
                Chart {
                    ForEach(data.indices, id: \.self) { i in
                        if filled {
                            AreaMark(x: .value("Time", data[i].0), y: .value(name, data[i].1)).foregroundStyle(theme.accent.opacity(0.14))
                        }
                        LineMark(x: .value("Time", data[i].0), y: .value(name, data[i].1)).foregroundStyle(theme.accent).lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
                    }
                    if let pick {
                        RuleMark(x: .value("Time", pick.0)).foregroundStyle(theme.secondary.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1))
                        PointMark(x: .value("Time", pick.0), y: .value(name, pick.1)).foregroundStyle(theme.accent).symbolSize(64)
                    }
                }
                .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.line.opacity(0.5))
                    AxisValueLabel { if let n = v.as(Double.self) { Text(n.formatted(.number.precision(.fractionLength(0)))).frame(width: 38, alignment: .leading) } }
                        .font(theme.readout(9, .regular)).foregroundStyle(theme.secondary)
                } }
                .chartXAxis { AxisMarks(values: ticks) { _ in
                    AxisValueLabel(format: .dateTime.hour().minute()).font(theme.readout(9, .regular)).foregroundStyle(theme.secondary)
                } }
                .chartYScale(domain: 0...max(1, (data.map(\.1).max() ?? 1) * 1.12))
                .chartOverlay { proxy in
                    GeometryReader { g in
                        Rectangle().fill(.clear).contentShape(Rectangle()).onContinuousHover { phase in
                            if case .active(let p) = phase { hovered = proxy.value(atX: p.x - g[proxy.plotAreaFrame].minX) } else { hovered = nil }
                        }
                    }
                }
                .frame(height: filled ? 110 : 80)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name) history, from \(Int(data[0].1)) to \(Int(data[data.count - 1].1)) \(unit), peak \(Int(data.map(\.1).max() ?? 0)) \(unit)")
        }
    }
}
