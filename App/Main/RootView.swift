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
    @EnvironmentObject private var explorer: Explorer
    @Environment(\.openWindow) private var openWindow
    @State private var isVisible = true

    var body: some View {
        let theme = Theme.of(settings.current.theme)
        HStack(spacing: 0) {
            ZStack {
                if explorer.showsLogbook { LogbookView().transition(.opacity) } else {
                    ExplorerMap(paused: !isVisible).overlay(alignment: .bottomTrailing) { Attribution(theme: theme).padding(10) }.transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.3), value: explorer.showsLogbook)
            Rectangle().fill(theme.line.opacity(0.45)).frame(width: 1)
            VStack(alignment: .leading, spacing: 0) {
                header(theme).padding(EdgeInsets(top: 34, leading: 26, bottom: 22, trailing: 26))
                ZStack(alignment: .topLeading) {
                    switch explorer.panel {
                    case .overview: overview(theme)
                    case .search: SearchView()
                    case .aircraft(let id): FlightDetailView().id(id)
                    case .airport(let icao): AirportView(icao: icao).id(icao)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(width: 382)
            .background(theme.panel)
        }
        .background(theme.background)
        .ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { n in
            if let w = n.object as? NSWindow, w.identifier?.rawValue.hasPrefix(WindowID.main) == true { isVisible = w.occlusionState.contains(.visible) }
        }
    }

    private func header(_ theme: Theme) -> some View {
        HStack(alignment: .top, spacing: 16) {
            if explorer.panel == .overview {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tracker.placeName.isEmpty ? "Overhead" : tracker.placeName).font(theme.label(15, .semibold)).foregroundColor(theme.text).lineLimit(1)
                    StatusLamp(showsText: true)
                }
            } else {
                Button { explorer.close() } label: { Label("Back", systemImage: "chevron.left").font(theme.label(14, .medium)).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundColor(theme.accent).keyboardShortcut(.cancelAction)
                if tracker.isDemo { Text("Sample").font(theme.label(13, .medium)).foregroundColor(Theme.caution) }
            }
            Spacer(minLength: 0)
            icon("magnifyingglass", "Search", explorer.panel == .search, theme) { explorer.openSearch() }.keyboardShortcut("f", modifiers: .command)
            icon("book", explorer.showsLogbook ? "Show map" : "Logbook", explorer.showsLogbook, theme) { explorer.showsLogbook.toggle() }.keyboardShortcut("l", modifiers: .command)
            icon("gearshape", "Settings", false, theme) { openWindow(id: WindowID.settings) }
        }
    }

    private func icon(_ name: String, _ label: String, _ on: Bool, _ theme: Theme, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 15)).frame(width: 20, height: 20).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundColor(on ? theme.accent : theme.secondary).help(label).accessibilityLabel(label)
    }

    private func overview(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { if let a = tracker.featured { explorer.select(a) } } label: { FlightPanel().contentShape(Rectangle()) }
                .buttonStyle(.plain).help("Show everything about this flight")
            Hairline(theme: theme).padding(.vertical, 20)
            NearbyList()
            RadiusDial().padding(.top, 12)
        }
        .padding(EdgeInsets(top: 0, leading: 26, bottom: 24, trailing: 26))
    }
}

/// Every aircraft in range, filtered and sorted the way the viewer likes.
struct NearbyList: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var tracker: FlightTracker
    @EnvironmentObject private var explorer: Explorer
    @State private var kind = Kind.all
    @State private var order = Order.distance

    enum Kind: String, CaseIterable, Identifiable {
        case all = "All aircraft", airline = "Airliners", light = "Light aircraft", helicopter = "Helicopters", military = "Military"
        var id: String { rawValue }
        func includes(_ a: Aircraft, airline: String?) -> Bool {
            switch self {
            case .all: return true
            case .airline: return airline != nil
            case .light: return a.silhouette == .light
            case .helicopter: return a.silhouette == .helicopter
            case .military: return a.isMilitary
            }
        }
    }
    enum Order: String, CaseIterable, Identifiable { case distance = "Distance", altitude = "Altitude", speed = "Speed"; var id: String { rawValue } }

    var body: some View {
        let theme = Theme.of(settings.current.theme), fmt = FlightFormatter(units: settings.current.units), list = shown
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Menu(kind.rawValue) { Picker("Show", selection: $kind) { ForEach(Kind.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.inline) }
                Text("\(list.count)").font(theme.readout(12)).foregroundColor(theme.secondary)
                Spacer()
                Menu(order.rawValue) { Picker("Sort by", selection: $order) { ForEach(Order.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.inline) }
            }
            .menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true).font(theme.label(12, .medium)).tint(theme.secondary)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(list) { a in
                        let on = a.id == tracker.featuredID
                        Button { explorer.select(a) } label: {
                            HStack(spacing: 10) {
                                AircraftIcon(kind: a.silhouette, heading: a.track ?? 0, size: 13).foregroundColor(a.isEmergency ? Theme.alarm : on ? theme.accent : theme.secondary)
                                Text(tracker.title(a)).foregroundColor(on ? theme.accent : theme.text).frame(width: 78, alignment: .leading)
                                Text(tracker.routes[a.id].map { "\($0.origin.code)–\($0.destination.code)" } ?? a.typeCode ?? "").foregroundColor(theme.secondary)
                                Spacer(minLength: 4)
                                Text(value(a, fmt)).foregroundColor(on ? theme.accent : theme.text)
                            }
                            .font(theme.readout(12, .regular)).lineLimit(1).padding(.vertical, 6).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var shown: [Aircraft] {
        let list = tracker.aircraft.filter { kind == .all || kind.includes($0, airline: tracker.airline($0)) }
        switch order {
        case .distance: return list
        case .altitude: return list.sorted { $0.altitudeFeet ?? -9999 > $1.altitudeFeet ?? -9999 }
        case .speed: return list.sorted { $0.groundSpeedKnots ?? 0 > $1.groundSpeedKnots ?? 0 }
        }
    }

    private func value(_ a: Aircraft, _ fmt: FlightFormatter) -> String {
        switch order {
        case .distance: return fmt.distance(tracker.distance(a)).joined
        case .altitude: return fmt.altitude(a).joined
        case .speed: return fmt.speed(a).joined
        }
    }
}

/// adsb.fi requires a visible citation and link; adsb.lol data is ODbL.
struct Attribution: View {
    @EnvironmentObject private var tracker: FlightTracker
    var theme: Theme
    var body: some View {
        if let s = tracker.source, !tracker.isDemo, let url = URL(string: s == "adsb.lol" ? "https://www.adsb.lol" : "https://adsb.fi") {
            let when = Edition.isOpenData ? tracker.lastUpdate.map { ", updated " + $0.formatted(date: .omitted, time: .shortened) } ?? "" : ""
            Link("Flight data: \(s)\(when)", destination: url).font(theme.label(10)).foregroundColor(theme.secondary)
        }
    }
}
