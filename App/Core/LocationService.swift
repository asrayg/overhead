import CoreLocation

@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum State: Equatable { case idle, locating, located, denied, unavailable }

    @Published private(set) var state = State.idle
    @Published private(set) var place: SavedPlace?

    private let manager = CLLocationManager()
    private static let key = "lastKnownPlace"

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.distanceFilter = 1000
        // Start from where we last were, so the app is useful before a new fix arrives.
        place = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(SavedPlace.self, from: $0) }
    }

    /// Asks for permission the first time, then follows the Mac as it moves.
    func start() {
        switch manager.authorizationStatus {
        case .denied, .restricted: state = .denied
        case .notDetermined:
            state = .locating
            manager.requestWhenInUseAuthorization()
        default:
            if state != .located { state = .locating }
            manager.startUpdatingLocation()
        }
    }

    func stop() { manager.stopUpdatingLocation() }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in if self.state != .idle { self.start() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last, l.horizontalAccuracy >= 0 else { return }
        Task { @MainActor in await self.accept(l) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let denied = (error as? CLError)?.code == .denied
        Task { @MainActor in
            if denied { self.state = .denied } else if self.state != .located { self.state = .unavailable }
        }
    }

    private func accept(_ l: CLLocation) async {
        let c = Coordinate(l.coordinate)
        state = .located
        if let place, place.coordinate.distance(to: c) < 500 { return }
        update(SavedPlace(name: "Current location", coordinate: c))
        if let mark = try? await CLGeocoder().reverseGeocodeLocation(l).first, let name = mark.locality ?? mark.name, place?.coordinate == c {
            update(SavedPlace(name: name, coordinate: c))
        }
    }

    private func update(_ p: SavedPlace) {
        place = p
        if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: Self.key) }
    }

    enum SearchError: Error { case notFound, offline }

    /// Accepts "lat, lon", an airport code, or any place name.
    static func search(_ text: String) async throws -> SavedPlace {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = q.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        if parts.count == 2, q.split(separator: ",").count == 2 {
            let c = Coordinate(latitude: parts[0], longitude: parts[1])
            guard c.isValid else { throw SearchError.notFound }
            return SavedPlace(name: String(format: "%.2f, %.2f", c.latitude, c.longitude), coordinate: c)
        }
        if (3...4).contains(q.count), q == q.uppercased(), let a = ReferenceData.shared.airports.first(where: { $0.iata == q || $0.icao == q }) {
            return SavedPlace(name: a.name, coordinate: a.coordinate)
        }
        do {
            guard let m = try await CLGeocoder().geocodeAddressString(q).first, let l = m.location else { throw SearchError.notFound }
            return SavedPlace(name: m.locality ?? m.name ?? q, coordinate: Coordinate(l.coordinate))
        } catch let e as CLError where e.code == .network { throw SearchError.offline } catch { throw SearchError.notFound }
    }
}
