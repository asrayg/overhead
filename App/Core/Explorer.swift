import Combine
import Foundation

/// Drives the main window: where the map is pointed, what is selected, and everything known about it.
@MainActor
final class Explorer: ObservableObject {
    enum Panel: Equatable { case overview, search, aircraft(String), airport(String) }
    enum Load<T: Equatable>: Equatable { case loading, none, failed, ready(T) }
    struct Camera: Equatable { var center: Coordinate; var radius: Double }

    @Published private(set) var panel = Panel.overview
    @Published var showsLogbook = false
    /// nil follows home.
    @Published var camera: Camera? { didSet { if camera != oldValue { cameraMoved() } } }
    @Published private(set) var explored: [Aircraft] = []
    @Published private(set) var visibleAirports: [Airport] = []
    @Published private(set) var visibleRunways: [Runway] = []
    @Published private(set) var trace: Load<FlightTrace> = .none
    @Published private(set) var photo: Load<AircraftPhoto> = .none
    @Published private(set) var remoteRoute: FlightRoute?
    @Published private(set) var weather: Load<AirportWeather> = .none
    /// The selected aircraft when it isn't in the local sky.
    @Published private(set) var followed: Aircraft?
    @Published private(set) var lostContact = false

    let details: DetailService
    private let tracker: FlightTracker
    private var bag: Set<AnyCancellable> = []
    private var loadTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var cameraTask: Task<Void, Never>?
    private var returnTo = Panel.overview

    init(tracker: FlightTracker, details: DetailService = DetailService()) {
        self.tracker = tracker
        self.details = details
        // A new home or a switch to demo mode makes the old view meaningless.
        tracker.$center.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.camera = nil
            self?.close()
        }.store(in: &bag)
        tracker.$airports.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refreshAirports() }.store(in: &bag)
    }

    // MARK: Selection

    var selectedID: String? { if case .aircraft(let id) = panel { return id } else { return nil } }

    var selected: Aircraft? {
        guard let id = selectedID else { return nil }
        return tracker.aircraft.first { $0.id == id } ?? explored.first { $0.id == id } ?? (followed?.id == id ? followed : nil)
    }

    /// Everything to draw: the local sky, the region being explored and the flight being followed.
    var mapAircraft: [Aircraft] {
        var seen = Set(tracker.aircraft.map(\.id)), out = tracker.aircraft
        for a in explored + [followed].compactMap({ $0 }) where seen.insert(a.id).inserted { out.append(a) }
        return out
    }

    func route(for a: Aircraft) -> FlightRoute? { tracker.routes[a.id] ?? (a.id == selectedID ? remoteRoute : nil) }

    func select(_ a: Aircraft, bringIntoView: Bool = false) {
        if case .aircraft = panel {} else { returnTo = panel }
        let isLocal = tracker.aircraft.contains { $0.id == a.id }
        followed = isLocal ? nil : a
        lostContact = false
        trace = .loading; photo = .loading; remoteRoute = nil
        panel = .aircraft(a.id)
        if isLocal { tracker.feature(a.id) }
        if bringIntoView { camera = Camera(center: a.coordinate, radius: isLocal ? tracker.settings.current.radius.metres : 60_000) }
        load(a)
        startFollowing()
    }

    func select(_ airport: Airport, bringIntoView: Bool = false) {
        returnTo = .overview
        panel = .airport(airport.icao)
        followed = nil
        if bringIntoView { camera = Camera(center: airport.coordinate, radius: 12_000) }
        loadTask?.cancel()
        weather = .loading
        loadTask = Task { [weak self, details] in
            do {
                let w = try await details.weather(icao: airport.icao)
                if !Task.isCancelled { self?.weather = w.map { .ready($0) } ?? .none }
            } catch { if !Task.isCancelled { self?.weather = .failed } }
        }
        startFollowing()
    }

    func openSearch() { showsLogbook = false; panel = .search }

    func close() {
        loadTask?.cancel()
        panel = panel == returnTo ? .overview : returnTo
        returnTo = .overview
        followed = nil; trace = .none; photo = .none; remoteRoute = nil
        startFollowing()
    }

    private func load(_ a: Aircraft) {
        loadTask?.cancel()
        if let demo = tracker.demo {
            trace = demo.trace(for: a).map { .ready($0) } ?? .none
            photo = .none
            return
        }
        let needsRoute = tracker.routes[a.id] == nil
        loadTask = Task { [weak self, details, routes = tracker.routeService] in
            async let photo = details.photo(hex: a.id)
            async let trace = details.trace(hex: a.id)
            let p = await photo
            guard !Task.isCancelled else { return }
            self?.photo = p.map { .ready($0) } ?? .none
            let t = await trace
            guard !Task.isCancelled else { return }
            self?.trace = t.map { $0.points.count > 1 ? .ready($0) : .none } ?? .failed
            if needsRoute, let callsign = a.callsign {
                for _ in 0..<3 {
                    if let stops = await routes.stops(for: callsign) {
                        if !Task.isCancelled { self?.remoteRoute = RouteVerifier.verifiedRoute(stops: stops, for: a) }
                        return
                    }
                    try? await Task.sleep(nanoseconds: 2_200_000_000)
                    if Task.isCancelled { return }
                }
            }
        }
    }

    // MARK: Polling beyond the local sky

    private var viewIsAway: Bool {
        guard let camera, let home = tracker.center else { return false }
        return camera.center.distance(to: home) + camera.radius > tracker.settings.current.radius.metres * 1.15
    }

    /// Runs only while the window needs something the local feed doesn't cover.
    private func startFollowing() {
        pollTask?.cancel()
        guard tracker.demo == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.selectedID != nil || self.viewIsAway else { return }
                if !self.tracker.power.isAsleep { await self.pollBeyond() }
                let wait = Edition.isOpenData ? await DailyAllowance.adsbLol.pace(watching: true) : 12
                try? await Task.sleep(nanoseconds: UInt64(wait * 1e9))
            }
        }
    }

    /// Shares the rate limits and daily budget of the local sky.
    private static let farChain = ProviderChain.standard()

    private func pollBeyond() async {
        if viewIsAway, let camera {
            // Providers answer up to 250 nautical miles; wider views show the busiest part around the centre.
            let radius = min(camera.radius * 1.4, 250 * Units.metresPerNauticalMile)
            if let list = try? await Self.farChain.fetch(around: camera.center, radius: radius).aircraft, !Task.isCancelled {
                explored = list.filter { !$0.onGround || camera.radius < 15_000 }
                    .sorted { $0.distance(from: camera.center) < $1.distance(from: camera.center) }.prefix(500).map { $0 }
            }
        }
        guard let id = selectedID, !Task.isCancelled,
              !tracker.aircraft.contains(where: { $0.id == id }), !explored.contains(where: { $0.id == id }) else { lostContact = false; return }
        if let found = try? await details.find(.hex(id)), !Task.isCancelled, selectedID == id {
            if let a = found.first { followed = a; lostContact = false } else { lostContact = true }
        }
    }

    // MARK: Camera

    var isAwayFromHome: Bool { camera != nil }

    func zoom(by factor: Double, in projection: MapProjection, around p: CGPoint? = nil) {
        let r = min(3_000_000, max(1_500, projection.radiusMetres * factor))
        camera = Camera(center: projection.center(zoomingTo: r, around: p ?? projection.focus), radius: r)
    }

    func pan(by d: CGSize, in projection: MapProjection) { camera = Camera(center: projection.moved(by: d), radius: projection.radiusMetres) }

    /// Frames the whole journey of the selected flight.
    func showWholeRoute() {
        guard let a = selected, let r = route(for: a) else { return }
        let ends = [r.origin.coordinate, r.destination.coordinate]
        let middle = ends[0].moved(bearing: ends[0].bearing(to: ends[1]), metres: ends[0].distance(to: ends[1]) / 2)
        camera = Camera(center: middle, radius: min(6_000_000, ends[0].distance(to: ends[1]) / 2 * 1.15))
    }

    private func cameraMoved() {
        cameraTask?.cancel()
        cameraTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let self else { return }
            self.refreshAirports()
            if !self.viewIsAway { self.explored = [] }
            self.startFollowing()
        }
    }

    private func refreshAirports() {
        guard let center = camera?.center ?? tracker.center else { visibleAirports = []; visibleRunways = []; return }
        let radius = camera?.radius ?? tracker.settings.current.radius.metres
        var list = ReferenceData.shared.airports(near: center, within: min(radius * 1.8, 900_000))
        if radius > 200_000 { list = list.filter { $0.kind == .large } }
        visibleAirports = Array(list.prefix(60))
        visibleRunways = radius < 60_000 ? visibleAirports.flatMap { AviationReference.shared.runways[$0.icao] ?? [] } : []
    }
}
