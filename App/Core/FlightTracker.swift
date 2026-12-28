import AppKit
import Combine
import Foundation
import WidgetKit

/// The heart of the app: polls the sky, picks the featured aircraft, and shares the result.
@MainActor
final class FlightTracker: ObservableObject {
    enum Status: Equatable { case needsLocation, connecting, live, delayed, offline, demo }

    @Published private(set) var aircraft: [Aircraft] = []
    @Published private(set) var featuredID: String?
    @Published private(set) var routes: [String: FlightRoute] = [:]
    @Published private(set) var routesPending: Set<String> = []
    @Published private(set) var trails: [String: [TrailPoint]] = [:]
    @Published private(set) var titles: [String: String] = [:]
    @Published private(set) var airports: [Airport] = []
    @Published private(set) var status = Status.connecting
    @Published private(set) var lastUpdate: Date?
    @Published private(set) var source: String?
    @Published private(set) var center: Coordinate?
    @Published private(set) var placeName = ""

    let settings: SettingsStore
    let location: LocationService
    let power: PowerMonitor
    private let chain: ProviderChain
    let routeService: RouteService
    private(set) var demo: DemoSky?
    private var pollTask: Task<Void, Never>?
    private var rotateTask: Task<Void, Never>?
    private var routeTask: Task<Void, Never>?
    private var bag: Set<AnyCancellable> = []
    /// Where each aircraft was being drawn when its last fix arrived, so it glides onto the new one.
    private var glides: [String: (from: Coordinate, to: Coordinate, start: Date)] = [:]
    private var pinnedUntil = Date.distantPast
    private var lastWidgetReload = Date.distantPast
    private var widgetSignature = ""

    /// Data older than this is not "live" and is cleared rather than left looking current.
    static let expiry: TimeInterval = Edition.isOpenData ? 11 * 60 : 5 * 60

    init(settings: SettingsStore, location: LocationService, power: PowerMonitor,
         chain: ProviderChain = .standard(), routeService: RouteService = RouteService()) {
        self.settings = settings
        self.location = location
        self.power = power
        self.chain = chain
        self.routeService = routeService
    }

    func start() {
        // Anything that changes what we're looking at restarts the loop with an immediate fetch.
        let inputs = settings.$current.map { "\($0.onboarded)|\($0.demoMode)|\(String(describing: $0.manualPlace))|\($0.radius)" }.removeDuplicates()
        inputs.combineLatest(location.$place.removeDuplicates(), power.$isAsleep.removeDuplicates())
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.restart() }.store(in: &bag)
        if Edition.isOpenData {
            // Background updates are minutes apart, so catch up when someone comes to look.
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification).sink { [weak self] _ in
                guard let self, let last = self.lastUpdate, Date().timeIntervalSince(last) > 30 else { return }
                self.restart()
            }.store(in: &bag)
        }
        settings.$current.map(\.switchInterval).removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.restartRotation() }.store(in: &bag)
        settings.$current.map { "\($0.theme)\($0.units)" }.removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.share() }.store(in: &bag)
    }

    var featured: Aircraft? { aircraft.first { $0.id == featuredID } }
    var isDemo: Bool { settings.current.demoMode }
    func title(_ a: Aircraft) -> String { titles[a.id] ?? FlightIdentity(a).title }
    func airline(_ a: Aircraft) -> String? { isDemo ? DemoSky.airline(for: a) : FlightIdentity(a).airline }
    func distance(_ a: Aircraft) -> Double { center.map { a.distance(from: $0) } ?? 0 }

    /// Chosen by hand: hold it for a while before the rotation resumes.
    func feature(_ id: String) {
        featuredID = id
        pinnedUntil = Date().addingTimeInterval(120)
        lookUpRoutes()
    }

    func displayPosition(_ a: Aircraft, _ date: Date) -> Coordinate {
        let target = a.position(at: date, limit: Edition.isOpenData ? 120 : 60)
        guard let g = glides[a.id] else { return target }
        let t = date.timeIntervalSince(g.start) / 2.5
        guard t < 1 else { return target }
        let k = pow(1 - max(0, t), 3)
        return Coordinate(latitude: target.latitude + (g.from.latitude - g.to.latitude) * k,
                          longitude: target.longitude + (g.from.longitude - g.to.longitude) * k)
    }

    // MARK: Polling

    private func restart() {
        pollTask?.cancel()
        let s = settings.current
        let place = s.manualPlace ?? location.place ?? (s.demoMode ? DemoSky.fallbackPlace : nil)
        let nextDemo = s.demoMode ? place.map { DemoSky(center: $0.coordinate) } : nil
        if place?.coordinate != center || (demo == nil) != (nextDemo == nil) { clear() }
        demo = nextDemo
        center = place?.coordinate
        placeName = place?.name ?? ""
        guard s.onboarded, let place else { status = .needsLocation; return }
        airports = ReferenceData.shared.airports(near: place.coordinate, within: s.radius.metres * 1.8)
        guard !power.isAsleep else { return }
        if lastUpdate == nil { status = s.demoMode ? .demo : .connecting }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                guard let wait = await self?.nextWait() else { return }
                try? await Task.sleep(nanoseconds: UInt64(wait * 1e9))
            }
        }
    }

    private func nextWait() async -> TimeInterval {
        if demo != nil { return 10 }
        if Edition.isOpenData { return await DailyAllowance.adsbLol.pace(watching: NSApp?.isActive ?? false) }
        return power.shouldSave(settings.current.powerSaving) ? 30 : 18
    }

    private func refresh() async {
        guard let center else { return }
        let radius = settings.current.radius.metres
        if let demo {
            apply(demo.aircraft(radius: radius), source: "Sample data", at: Date(), status: .demo)
            return
        }
        do {
            let report = try await chain.fetch(around: center, radius: radius)
            guard !Task.isCancelled else { return }
            apply(report.aircraft, source: report.source, at: report.date, status: .live)
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            if let lastUpdate, Date().timeIntervalSince(lastUpdate) < Self.expiry {
                status = .delayed
            } else {
                clear()
                status = .offline
            }
        }
    }

    private func clear() {
        aircraft = []; trails = [:]; titles = [:]; routes = [:]; routesPending = []; glides = [:]
        featuredID = nil; lastUpdate = nil; source = nil
    }

    private func apply(_ all: [Aircraft], source: String, at now: Date, status: Status) {
        guard let center else { return }
        let ranked = AircraftSelector.ranked(all, around: center, radius: settings.current.radius.metres, now: now)
        let previous = Dictionary(aircraft.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var glides: [String: (from: Coordinate, to: Coordinate, start: Date)] = [:]
        var trails: [String: [TrailPoint]] = [:]
        for a in ranked {
            var trail = self.trails[a.id] ?? []
            if trail.last.map({ $0.coordinate != a.coordinate && $0.date < a.positionDate }) ?? true {
                trail.append(TrailPoint(coordinate: a.coordinate, date: a.positionDate))
            }
            trails[a.id] = trail.suffix(40)
            if let old = previous[a.id] { glides[a.id] = (displayPosition(old, now), a.position(at: now), now) }
        }
        self.glides = glides
        self.trails = trails
        titles = Dictionary(ranked.map { ($0.id, FlightIdentity($0).title) }, uniquingKeysWith: { a, _ in a })
        aircraft = ranked
        self.source = source
        lastUpdate = now
        self.status = status
        featuredID = AircraftSelector.resolve(current: settings.current.switchInterval == .never && now > pinnedUntil ? nil : featuredID, in: ranked)
        reverifyRoutes()
        lookUpRoutes()
        share()
    }

    // MARK: Rotation

    private func restartRotation() {
        rotateTask?.cancel()
        let interval = settings.current.switchInterval
        guard interval != .never else { return }
        rotateTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval.rawValue) * 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                guard Date() > self.pinnedUntil, !self.power.isAsleep else { continue }
                self.featuredID = AircraftSelector.next(after: self.featuredID, in: self.aircraft)
                self.lookUpRoutes()
            }
        }
    }

    // MARK: Routes

    /// Flights turn; a route that stops making sense is withdrawn.
    private func reverifyRoutes() {
        let live = Dictionary(aircraft.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        routes = routes.filter { id, r in live[id].map { isDemo || RouteVerifier.isPlausible(r, for: $0) } ?? false }
    }

    /// Featured first, then the rest of the rotation, one polite request at a time.
    private func lookUpRoutes() {
        if let demo {
            routes = Dictionary(aircraft.compactMap { a in demo.route(for: a).map { (a.id, $0) } }, uniquingKeysWith: { a, _ in a })
            return
        }
        routeTask?.cancel()
        let wanted = ([featured].compactMap { $0 } + aircraft.prefix(AircraftSelector.rotationPool)).filter { routes[$0.id] == nil && $0.callsign != nil }
        routeTask = Task { [weak self] in
            for a in wanted {
                guard let self, let callsign = a.callsign, !Task.isCancelled else { return }
                if self.routes[a.id] != nil { continue }
                self.routesPending.insert(a.id)
                var stops = await self.routeService.stops(for: callsign)
                if stops == nil {
                    try? await Task.sleep(nanoseconds: 2_200_000_000)
                    if !Task.isCancelled { stops = await self.routeService.stops(for: callsign) }
                }
                self.routesPending.remove(a.id)
                guard !Task.isCancelled else { return }
                if let stops, let route = RouteVerifier.verifiedRoute(stops: stops, for: a) {
                    self.routes[a.id] = route
                    if a.id == self.featuredID { self.share() }
                }
            }
        }
    }

    // MARK: Widgets

    private func share() {
        guard let center, let lastUpdate else { return }
        let s = settings.current, top = Array(aircraft.prefix(20))
        let snapshot = SkySnapshot(date: lastUpdate, center: center, placeName: placeName, radius: s.radius, units: s.units, theme: s.theme,
                                   isDemo: s.demoMode, source: source ?? "", aircraft: top, featuredID: featuredID,
                                   routes: routes.filter { r in top.contains { $0.id == r.key } })
        Task.detached(priority: .utility) { SharedStore.save(snapshot) }
        // Reloads are budgeted by the system: ask at once when the look changes, otherwise every quarter hour.
        let signature = "\(s.theme)\(s.units)\(s.radius)\(s.demoMode)\(placeName)"
        if signature != widgetSignature || Date().timeIntervalSince(lastWidgetReload) > 15 * 60 {
            widgetSignature = signature
            lastWidgetReload = Date()
            Task {
                try? await Task.sleep(nanoseconds: 1_000_000_000)   // let the file land first
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }
}
