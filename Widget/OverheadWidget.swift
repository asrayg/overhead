import SwiftUI
import WidgetKit

struct SkyEntry: TimelineEntry {
    var date: Date
    var sky: SkySnapshot?
    var map: CGImage?
}

struct SkyProvider: TimelineProvider {
    private static func sample() -> SkySnapshot {
        let place = DemoSky.fallbackPlace, radius = TrackingRadius.twentyFive
        let demo = DemoSky(center: place.coordinate)
        let list = AircraftSelector.ranked(demo.aircraft(radius: radius.metres), around: place.coordinate, radius: radius.metres)
        return SkySnapshot(date: Date(), center: place.coordinate, placeName: place.name, radius: radius, units: .imperial, theme: .midnight,
                           isDemo: true, source: "Sample", aircraft: list, featuredID: list.first { demo.route(for: $0) != nil }?.id,
                           routes: Dictionary(uniqueKeysWithValues: list.compactMap { a in demo.route(for: a).map { (a.id, $0) } }))
    }

    func placeholder(in context: Context) -> SkyEntry { SkyEntry(date: Date(), sky: Self.sample()) }

    func getSnapshot(in context: Context, completion: @escaping (SkyEntry) -> Void) {
        Task {
            var sky = SharedStore.load()
            if sky == nil && context.isPreview { sky = Self.sample() }
            completion(await entry(sky, context.family))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SkyEntry>) -> Void) {
        Task {
            let sky = await refreshed(SharedStore.load())
            let now = await entry(sky, context.family)
            var entries = [now]
            // Relabels itself "Last seen" if macOS doesn't grant another refresh in time.
            if let sky, !sky.isDemo, !sky.isStale(at: Date()) {
                entries.append(SkyEntry(date: sky.date.addingTimeInterval(SkySnapshot.staleAfter + 1), sky: sky, map: now.map))
            }
            // A request, not a promise: WidgetKit decides the actual cadence.
            completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(15 * 60))))
        }
    }

    /// If the app hasn't written recently (it may not be running), look at the sky directly.
    private func refreshed(_ saved: SkySnapshot?) async -> SkySnapshot? {
        guard var sky = saved, !sky.isDemo, Date().timeIntervalSince(sky.date) > (Edition.isOpenData ? 840 : 120) else { return saved }
        #if OPEN_DATA
        let feed = CommunityFeed.adsbLol()
        guard await DailyAllowance.widget.take() else { return saved }
        #else
        let feed = CommunityFeed.adsbFi()
        #endif
        guard let all = try? await feed.aircraft(around: sky.center, radius: sky.radius.metres) else { return saved }
        sky.aircraft = Array(AircraftSelector.ranked(all, around: sky.center, radius: sky.radius.metres).prefix(20))
        sky.featuredID = sky.aircraft.first?.id
        sky.date = Date()
        sky.source = feed.name
        sky.routes = [:]
        if let a = sky.featured, let callsign = a.callsign,
           let stops = await RouteService().stops(for: callsign), let route = RouteVerifier.verifiedRoute(stops: stops, for: a) {
            sky.routes[a.id] = route
        }
        return sky
    }

    private func entry(_ sky: SkySnapshot?, _ family: WidgetFamily) async -> SkyEntry {
        guard let sky, family == .systemLarge else { return SkyEntry(date: Date(), sky: sky) }
        let map = await BaseMapRenderer.shared.image(for: LargeFace.projection(sky), theme: .of(sky.theme))
        return SkyEntry(date: Date(), sky: sky, map: map)
    }
}

struct SkyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: SkyEntry
    var body: some View {
        let theme = Theme.of(entry.sky?.theme ?? .midnight)
        Group {
            if let sky = entry.sky {
                switch family {
                case .systemSmall: SmallFace(sky: sky, now: entry.date)
                case .systemMedium: MediumFace(sky: sky, now: entry.date)
                default: LargeFace(sky: sky, now: entry.date, map: entry.map)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    AircraftIcon(heading: 45, size: 18).foregroundColor(theme.accent)
                    Spacer()
                    Text("Open Overhead").font(theme.label(15, .medium)).foregroundColor(theme.text)
                    Text("Choose a location to see what's flying above you.").font(theme.label(11)).foregroundColor(theme.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .instrumentBackground(theme.background)
    }
}

private extension View {
    @ViewBuilder func instrumentBackground(_ color: Color) -> some View {
        if #available(macOS 14.0, *) {
            containerBackground(color, for: .widget)
        } else {
            padding(16).frame(maxWidth: .infinity, maxHeight: .infinity).background(color)
        }
    }
}

@main
struct OverheadWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OverheadSky", provider: SkyProvider()) { SkyWidgetView(entry: $0) }
            .configurationDisplayName("Overhead")
            .description("The aircraft flying closest to you.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
