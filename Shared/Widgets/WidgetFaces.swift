import SwiftUI

/// Widget layouts, kept free of WidgetKit so the app can preview and test-render them.
struct SmallFace: View {
    var sky: SkySnapshot
    var now: Date
    var body: some View {
        let theme = Theme.of(sky.theme), fmt = FlightFormatter(units: sky.units)
        VStack(alignment: .leading, spacing: 0) {
            FaceHeader(sky: sky, now: now)
            if let a = sky.featured {
                Spacer(minLength: 4)
                Text(FlightIdentity(a).title).font(theme.readout(27, .semibold)).foregroundColor(theme.text)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(sky.airline(of: a) ?? a.modelName ?? "Operator unknown").font(theme.label(11)).foregroundColor(theme.secondary).lineLimit(1)
                Spacer(minLength: 6)
                HStack(alignment: .top) {
                    Reading("ALT", fmt.altitude(a), theme, size: 14)
                    Spacer(minLength: 4)
                    Reading("DIST", fmt.distance(a.distance(from: sky.center)), theme, size: 14)
                }
            } else { QuietFace(sky: sky) }
        }
    }
}

struct MediumFace: View {
    var sky: SkySnapshot
    var now: Date
    var body: some View {
        let theme = Theme.of(sky.theme), fmt = FlightFormatter(units: sky.units)
        VStack(alignment: .leading, spacing: 0) {
            FaceHeader(sky: sky, now: now)
            if let a = sky.featured {
                Spacer(minLength: 6)
                HStack(alignment: .firstTextBaseline) {
                    Text(FlightIdentity(a).title).font(theme.readout(16, .semibold)).foregroundColor(theme.accent)
                    Text(a.modelName ?? "Aircraft type unavailable").font(theme.label(12)).foregroundColor(theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                RouteLine(route: sky.routes[a.id], position: a.coordinate, theme: theme, codeSize: 27, showsCities: false)
                Spacer(minLength: 8)
                HStack(alignment: .top) {
                    Reading("ALTITUDE", fmt.altitude(a), theme, size: 15)
                    Spacer()
                    Reading("SPEED", fmt.speed(a), theme, size: 15)
                    Spacer()
                    Reading("DISTANCE", fmt.distance(a.distance(from: sky.center)), theme, size: 15)
                }
            } else { QuietFace(sky: sky) }
        }
    }
}

struct LargeFace: View {
    var sky: SkySnapshot
    var now: Date
    var map: CGImage?
    static let mapSize = CGSize(width: 330, height: 178)

    static func projection(_ sky: SkySnapshot, _ size: CGSize = mapSize) -> MapProjection {
        MapProjection(center: sky.center, radius: sky.radius.metres, size: size, fill: 0.92)
    }

    var body: some View {
        let theme = Theme.of(sky.theme), fmt = FlightFormatter(units: sky.units)
        VStack(alignment: .leading, spacing: 0) {
            FaceHeader(sky: sky, now: now)
            Spacer(minLength: 8)
            GeometryReader { g in
                ZStack {
                    if let map { Image(decorative: map, scale: 1).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped() }
                    Canvas { ctx, size in
                        SkyPainter(projection: Self.projection(sky, size), theme: theme, units: sky.units, aircraft: sky.aircraft,
                                   featuredID: sky.featured?.id, route: sky.featured.flatMap { sky.routes[$0.id] },
                                   titles: Dictionary(uniqueKeysWithValues: sky.aircraft.prefix(6).map { ($0.id, FlightIdentity($0).title) }),
                                   locate: { a, _ in a.coordinate }, iconSize: 13).draw(&ctx, at: sky.date)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .background(theme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            Spacer(minLength: 10)
            if let a = sky.featured {
                HStack(alignment: .firstTextBaseline) {
                    Text(FlightIdentity(a).title).font(theme.readout(19, .semibold)).foregroundColor(theme.accent)
                    Text([sky.airline(of: a), a.modelName].compactMap { $0 }.joined(separator: "  ")).font(theme.label(11))
                        .foregroundColor(theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                RouteLine(route: sky.routes[a.id], position: a.coordinate, theme: theme, codeSize: 19, showsCities: false)
                Spacer(minLength: 8)
                HStack(alignment: .top) {
                    Reading("ALTITUDE", fmt.altitude(a), theme, size: 13)
                    Spacer()
                    Reading("SPEED", fmt.speed(a), theme, size: 13)
                    Spacer()
                    Reading("HEADING", fmt.heading(a), theme, size: 13)
                    Spacer()
                    Reading("DISTANCE", fmt.distance(a.distance(from: sky.center)), theme, size: 13)
                }
            } else { QuietFace(sky: sky).frame(height: 80) }
        }
    }
}

private struct FaceHeader: View {
    var sky: SkySnapshot
    var now: Date
    var body: some View {
        let theme = Theme.of(sky.theme)
        HStack(spacing: 5) {
            AircraftIcon(heading: 45, size: 10).foregroundColor(theme.accent)
            Text(sky.isDemo ? "Sample" : sky.isStale(at: now) ? "Last seen" : "Overhead").font(theme.label(10, .medium))
                .foregroundColor(sky.isDemo || sky.isStale(at: now) ? theme.accent : theme.secondary)
            Spacer(minLength: 2)
            Text(sky.date, style: .time).font(theme.readout(10)).foregroundColor(theme.secondary)
        }
        .lineLimit(1)
    }
}

private struct QuietFace: View {
    var sky: SkySnapshot
    var body: some View {
        let theme = Theme.of(sky.theme)
        VStack(alignment: .leading, spacing: 3) {
            Spacer(minLength: 0)
            Text("Clear skies").font(theme.label(17, .medium)).foregroundColor(theme.text)
            Text("Nothing within \(FlightFormatter(units: sky.units).radius(sky.radius).joined)").font(theme.label(11)).foregroundColor(theme.secondary)
            Spacer(minLength: 0)
        }
    }
}

/// A labelled instrument value.
struct Reading: View {
    var name: String
    var measure: Measure
    var theme: Theme
    var size: CGFloat
    init(_ name: String, _ measure: Measure, _ theme: Theme, size: CGFloat) {
        self.name = name; self.measure = measure; self.theme = theme; self.size = size
    }
    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.18) {
            Text(name).font(theme.label(max(8.5, size * 0.48), .medium)).foregroundColor(theme.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(measure.value).font(theme.readout(size)).foregroundColor(measure.isAvailable ? theme.text : theme.secondary)
                Text(measure.unit).font(theme.readout(max(8.5, size * 0.58), .regular)).foregroundColor(theme.secondary)
            }
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name.capitalized): \(measure.isAvailable ? measure.joined : "unavailable")")
    }
}

/// Origin, destination and verified progress; says so plainly when there is no route.
struct RouteLine: View {
    var route: FlightRoute?
    var position: Coordinate
    var theme: Theme
    var codeSize: CGFloat
    var showsCities = true
    var body: some View {
        if let route {
            HStack(alignment: .top, spacing: codeSize * 0.45) {
                end(route.origin, .leading)
                track(route.progress(at: position)).frame(height: codeSize * 1.2)
                end(route.destination, .trailing)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("From \(route.origin.name) to \(route.destination.name), \(Int(route.progress(at: position) * 100)) percent complete")
        } else {
            HStack(spacing: 8) {
                Rectangle().fill(theme.line).frame(width: 14, height: 1)
                Text("Route not available").font(theme.label(max(11, codeSize * 0.42))).foregroundColor(theme.secondary)
            }
            .frame(height: codeSize * 1.2)
        }
    }

    private func end(_ a: Airport, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 2) {
            Text(a.code).font(theme.readout(codeSize, .semibold)).foregroundColor(theme.text)
            if showsCities { Text(a.city ?? a.name).font(theme.label(max(10, codeSize * 0.32))).foregroundColor(theme.secondary).lineLimit(1) }
        }
        .fixedSize(horizontal: !showsCities, vertical: true)
    }

    private func track(_ progress: Double) -> some View {
        GeometryReader { g in
            let icon = min(16, codeSize * 0.6), x = icon / 2 + (g.size.width - icon) * progress, y = g.size.height / 2
            Path { $0.move(to: .init(x: 0, y: y)); $0.addLine(to: .init(x: max(0, x - icon * 0.8), y: y)) }.stroke(theme.accent, lineWidth: 1.25)
            Path { $0.move(to: .init(x: min(g.size.width, x + icon * 0.8), y: y)); $0.addLine(to: .init(x: g.size.width, y: y)) }
                .stroke(theme.line, style: StrokeStyle(lineWidth: 1.25, dash: [2, 4]))
            AircraftIcon(heading: 90, size: icon).foregroundColor(theme.accent).position(x: x, y: y)
        }
    }
}

#if DEBUG
extension SkySnapshot {
    static func sample(_ theme: ThemeID) -> SkySnapshot {
        let place = DemoSky.fallbackPlace, demo = DemoSky(center: place.coordinate), radius = TrackingRadius.twentyFive
        let list = AircraftSelector.ranked(demo.aircraft(radius: radius.metres), around: place.coordinate, radius: radius.metres)
        return SkySnapshot(date: Date(), center: place.coordinate, placeName: place.name, radius: radius, units: .imperial, theme: theme, isDemo: true,
                           source: "Sample data", aircraft: list, featuredID: list.first { demo.route(for: $0) != nil }?.id,
                           routes: Dictionary(uniqueKeysWithValues: list.compactMap { a in demo.route(for: a).map { (a.id, $0) } }))
    }
}

struct WidgetFaces_Previews: PreviewProvider {
    static var previews: some View {
        ForEach(ThemeID.allCases) { id in
            let sky = SkySnapshot.sample(id), bg = Theme.of(id).background
            VStack(spacing: 16) {
                SmallFace(sky: sky, now: Date()).padding(16).frame(width: 170, height: 170).background(bg)
                MediumFace(sky: sky, now: Date()).padding(16).frame(width: 364, height: 170).background(bg)
                LargeFace(sky: sky, now: Date()).padding(16).frame(width: 364, height: 382).background(bg)
            }
            .padding().previewDisplayName(id.title)
        }
    }
}
#endif
