import Foundation

/// One aircraft as broadcast over ADS-B. Everything the transponder might omit is optional.
struct Aircraft: Codable, Hashable, Identifiable, Sendable {
    var id: String                    // ICAO 24-bit address (hex)
    var callsign: String?
    var registration: String?
    var typeCode: String?
    var typeDescription: String?
    var category: String?
    var coordinate: Coordinate
    var altitudeFeet: Int?
    var onGround = false
    var groundSpeedKnots: Double?
    var track: Double?
    var verticalRate: Int?
    /// When the position was actually measured, not when it was downloaded.
    var positionDate: Date

    // Flight deck and airframe details. Many aircraft send only some of these, or none.
    var squawk: String?
    var emergency: String?
    var geometricAltitude: Int?
    var indicatedAirspeed: Double?
    var trueAirspeed: Double?
    var mach: Double?
    var roll: Double?
    var heading: Double?
    var selectedAltitude: Int?
    var selectedHeading: Double?
    var altimeterSetting: Double?
    var autopilotModes: [String]?
    var windDirection: Double?
    var windSpeed: Double?
    var outsideTemperature: Double?
    var flags: Int?
    var year: String?
    var owner: String?
    var sourceType: String?
    var signal: Double?

    var isMilitary: Bool { (flags ?? 0) & 1 != 0 }
    /// The aircraft uses a rotating privacy address, so its identity can change between flights.
    var usesPrivacyAddress: Bool { (flags ?? 0) & 4 != 0 }

    /// Dead-reckoned position. Extrapolation is capped so a silent aircraft stops rather than drifts away.
    func position(at date: Date, limit: TimeInterval = 60) -> Coordinate {
        guard !onGround, let track, let knots = groundSpeedKnots, knots > 30 else { return coordinate }
        let dt = min(max(0, date.timeIntervalSince(positionDate)), limit)
        return coordinate.moved(bearing: track, metres: knots * Units.metresPerSecondPerKnot * dt)
    }

    func distance(from origin: Coordinate) -> Double { origin.distance(to: coordinate) }

    enum Silhouette { case jet, light, helicopter }
    var silhouette: Silhouette {
        switch category {
        case "A7": return .helicopter
        case "A1", "B1", "B4": return .light
        default: return .jet
        }
    }
}

struct Airport: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case large = "L", medium = "M", small = "S" }
    var icao: String
    var iata: String?
    var name: String
    var city: String?
    var coordinate: Coordinate
    var kind: Kind = .large

    var id: String { icao }
    var code: String { iata ?? icao }
}

/// A route that has passed `RouteVerifier`; unverified routes are never stored in this type's users.
struct FlightRoute: Codable, Hashable, Sendable {
    var origin: Airport
    var destination: Airport

    /// Fraction of the journey flown, from great-circle distances.
    func progress(at position: Coordinate) -> Double {
        let flown = origin.coordinate.distance(to: position)
        let left = position.distance(to: destination.coordinate)
        guard flown + left > 0 else { return 0 }
        return min(1, max(0, flown / (flown + left)))
    }
}

/// Callsign databases go out of date and airlines reuse numbers. A route is only shown
/// when it agrees with where the aircraft is and which way it is pointing.
enum RouteVerifier {
    static func verifiedRoute(stops: [Airport], for aircraft: Aircraft) -> FlightRoute? {
        guard stops.count >= 2 else { return nil }
        return zip(stops, stops.dropFirst())
            .map { FlightRoute(origin: $0, destination: $1) }
            .filter { isPlausible($0, for: aircraft) }
            .min { detour($0, aircraft.coordinate) < detour($1, aircraft.coordinate) }
    }

    static func isPlausible(_ route: FlightRoute, for aircraft: Aircraft) -> Bool {
        let here = aircraft.coordinate
        let direct = route.origin.coordinate.distance(to: route.destination.coordinate)
        guard direct > 10_000 else { return false }
        // Real flights stray from the great circle, more so on long sectors.
        guard detour(route, here) < max(80_000, direct * 0.12) else { return false }
        // Near either airport, departure and arrival patterns can point anywhere.
        let toDestination = here.distance(to: route.destination.coordinate)
        let toOrigin = here.distance(to: route.origin.coordinate)
        guard min(toDestination, toOrigin) > 70_000, let track = aircraft.track else { return true }
        return Coordinate.angularDifference(track, here.bearing(to: route.destination.coordinate)) < 75
    }

    private static func detour(_ r: FlightRoute, _ p: Coordinate) -> Double {
        r.origin.coordinate.distance(to: p) + p.distance(to: r.destination.coordinate)
            - r.origin.coordinate.distance(to: r.destination.coordinate)
    }
}
