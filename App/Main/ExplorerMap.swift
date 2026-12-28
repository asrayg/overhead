import SwiftUI

/// The main window's map: drag or two-finger scroll to pan, pinch or wheel to zoom, click anything.
struct ExplorerMap: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    @EnvironmentObject private var explorer: Explorer
    @EnvironmentObject private var power: PowerMonitor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var paused: Bool
    @State private var dragStart: MapProjection?
    @State private var pointer: CGPoint?

    private static let insets = NSEdgeInsets(top: 44, left: 10, bottom: 34, right: 10)

    var body: some View {
        let theme = Theme.of(settings.current.theme)
        let calm = reduceMotion || power.shouldSave(settings.current.powerSaving)
        GeometryReader { g in
            if let home = tracker.center {
                let p = projection(home, g.size), sky = explorer.mapAircraft
                ZStack(alignment: .topLeading) {
                    BaseMapView(projection: p, theme: theme)
                    TimelineView(.animation(minimumInterval: calm ? 1 : 1.0 / 20, paused: paused)) { t in
                        Canvas { ctx, _ in painter(p, theme, sky, calm).draw(&ctx, at: t.date) }
                    }
                    ScrollCatcher { event, at in handle(event, at, p) }
                    if let pointer, dragStart == nil, let a = aircraft(near: pointer, p, sky) { callout(a, theme, at: pointer, in: g.size) }
                }
                .contentShape(Rectangle())
                .onContinuousHover { if case .active(let q) = $0 { pointer = q } else { pointer = nil } }
                .gesture(DragGesture(minimumDistance: 4).onChanged { d in
                    let start = dragStart ?? p
                    dragStart = start
                    explorer.pan(by: d.translation, in: start)
                }.onEnded { _ in dragStart = nil })
                .simultaneousGesture(SpatialTapGesture().onEnded { tap in click(tap.location, p, sky) })
                .overlay(alignment: .bottomLeading) { controls(theme, p).padding(14) }
            } else { theme.background }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Map of \(tracker.aircraft.count) nearby aircraft. The Nearby list has the same flights.")
    }

    private func projection(_ home: Coordinate, _ size: CGSize) -> MapProjection {
        let c = explorer.camera ?? .init(center: home, radius: settings.current.radius.metres)
        return MapProjection(center: c.center, radius: c.radius, size: size, insets: Self.insets, fill: 0.9)
    }

    private func painter(_ p: MapProjection, _ theme: Theme, _ sky: [Aircraft], _ calm: Bool) -> SkyPainter {
        let id = explorer.selectedID ?? tracker.featuredID
        let hero = sky.first { $0.id == id }, route = hero.flatMap { explorer.route(for: $0) }
        var s = SkyPainter(projection: p, theme: theme, units: settings.current.units, aircraft: sky, featuredID: id, route: route,
                           trails: tracker.trails, airports: ([route?.origin, route?.destination].compactMap { $0 }) + explorer.visibleAirports.filter { $0.icao != route?.origin.icao && $0.icao != route?.destination.icao },
                           titles: Dictionary(sky.prefix(80).map { ($0.id, tracker.title($0)) } + [hero].compactMap { $0 }.map { ($0.id, tracker.title($0)) }, uniquingKeysWith: { a, _ in a }),
                           locate: tracker.displayPosition, showsSweep: theme.id == .radar && !calm)
        s.observer = tracker.center
        s.ringMetres = settings.current.radius.metres
        s.runways = explorer.visibleRunways
        s.colourByAltitude = settings.current.colourByAltitude
        if explorer.selectedID != nil, case .ready(let t) = explorer.trace { s.path = t.points }
        if sky.count > 150 { s.iconSize = 13; s.maximumLabels = 30 }
        return s
    }

    private func aircraft(near q: CGPoint, _ p: MapProjection, _ sky: [Aircraft]) -> Aircraft? {
        let now = Date()
        return sky.map { a -> (Aircraft, CGFloat) in
            let c = p.point(tracker.displayPosition(a, now))
            return (a, hypot(c.x - q.x, c.y - q.y))
        }.filter { $0.1 < 20 }.min { $0.1 < $1.1 }?.0
    }

    private func click(_ q: CGPoint, _ p: MapProjection, _ sky: [Aircraft]) {
        if let a = aircraft(near: q, p, sky) { explorer.select(a); return }
        let airport = explorer.visibleAirports.map { a -> (Airport, CGFloat) in
            let c = p.point(a.coordinate)
            return (a, hypot(c.x - q.x, c.y - q.y))
        }.filter { $0.1 < 16 }.min { $0.1 < $1.1 }?.0
        if let airport { explorer.select(airport) }
    }

    private func handle(_ e: NSEvent, _ at: CGPoint, _ p: MapProjection) {
        switch e.type {
        case .magnify: explorer.zoom(by: 1 / max(0.2, 1 + e.magnification), in: p, around: at)
        case .scrollWheel where e.hasPreciseScrollingDeltas: explorer.pan(by: CGSize(width: e.scrollingDeltaX, height: e.scrollingDeltaY), in: p)
        case .scrollWheel: explorer.zoom(by: pow(1.15, -e.scrollingDeltaY), in: p, around: at)
        default: break
        }
    }

    private func callout(_ a: Aircraft, _ theme: Theme, at q: CGPoint, in size: CGSize) -> some View {
        let fmt = FlightFormatter(units: settings.current.units)
        return VStack(alignment: .leading, spacing: 3) {
            Text(tracker.title(a)).font(theme.readout(12, .semibold)).foregroundColor(theme.text)
            Text(a.modelName ?? "Type unavailable").font(theme.label(11)).foregroundColor(theme.secondary)
            Text("\(fmt.altitude(a).joined)   \(fmt.speed(a).joined)").font(theme.readout(11, .regular)).foregroundColor(theme.secondary)
        }
        .padding(9).background(theme.panel).overlay(Rectangle().stroke(theme.line.opacity(0.6), lineWidth: 1))
        .fixedSize().offset(x: q.x + 180 > size.width ? q.x - 180 : q.x + 16, y: min(q.y + 14, size.height - 80)).allowsHitTesting(false)
    }

    private func controls(_ theme: Theme, _ p: MapProjection) -> some View {
        HStack(spacing: 14) {
            control("plus", "Zoom in", theme) { explorer.zoom(by: 1 / 1.6, in: p) }.keyboardShortcut("+", modifiers: .command)
            control("minus", "Zoom out", theme) { explorer.zoom(by: 1.6, in: p) }.keyboardShortcut("-", modifiers: .command)
            if explorer.isAwayFromHome { control("location", "Back to my sky", theme) { explorer.camera = nil }.keyboardShortcut("0", modifiers: .command) }
            Toggle(isOn: $settings.current.colourByAltitude) { Text("Altitude") }.toggleStyle(QuietToggle(theme: theme)).help("Colour aircraft by altitude")
            if settings.current.colourByAltitude {
                HStack(spacing: 5) {
                    Text("0")
                    HStack(spacing: 0) { ForEach(0..<9, id: \.self) { i in Rectangle().fill(theme.altitudeColour(i * 5000)).frame(width: 9, height: 6) } }
                    Text(settings.current.units != .metric ? "40,000 ft" : "12,000 m")
                }
                .font(theme.readout(10, .regular)).foregroundColor(theme.secondary)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8).background(theme.panel.opacity(0.92))
    }

    private func control(_ icon: String, _ name: String, _ theme: Theme, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 18, height: 18).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundColor(theme.text).help(name).accessibilityLabel(name)
    }
}

private struct QuietToggle: ToggleStyle {
    var theme: Theme
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label.font(theme.label(12, .medium)).foregroundColor(configuration.isOn ? theme.accent : theme.secondary)
        }
        .buttonStyle(.plain).accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// SwiftUI on macOS 14 has no scroll-wheel gesture, so listen for events that land inside this view.
private struct ScrollCatcher: NSViewRepresentable {
    var onEvent: (NSEvent, CGPoint) -> Void

    final class Catcher: NSView {
        var onEvent: ((NSEvent, CGPoint) -> Void)?
        private var monitor: Any?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] e in
                guard let self, e.window === self.window else { return e }
                let p = self.convert(e.locationInWindow, from: nil)
                guard self.bounds.contains(p) else { return e }
                self.onEvent?(e, p)
                return nil
            }
        }
    }

    func makeNSView(context: Context) -> Catcher { let v = Catcher(); v.onEvent = onEvent; return v }
    func updateNSView(_ v: Catcher, context: Context) { v.onEvent = onEvent }
}
