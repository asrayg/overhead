import Foundation

/// Invented traffic for demonstration mode. The airlines are fictional so it can't be mistaken for the real sky.
struct DemoSky: Sendable {
    static let fallbackPlace = SavedPlace(name: "New York (sample)", coordinate: Coordinate(latitude: 40.70, longitude: -73.90))

    private struct Template {
        var callsign, airline, registration, type, category: String
        var heading, offset, altitude, knots, phase: Double
        var climb = 0
    }

    private static let templates: [Template] = [
        .init(callsign: "MD204", airline: "Meridian Air", registration: "X-MDNA", type: "A359", category: "A5", heading: 62, offset: 0.10, altitude: 36_000, knots: 480, phase: 0.42),
        .init(callsign: "NC88", airline: "Northern Cross", registration: "X-NCRS", type: "B789", category: "A5", heading: 245, offset: -0.22, altitude: 38_000, knots: 465, phase: 0.62),
        .init(callsign: "HL1471", airline: "Halcyon", registration: "X-HLCY", type: "A21N", category: "A3", heading: 310, offset: 0.34, altitude: 14_300, knots: 330, phase: 0.35, climb: 1800),
        .init(callsign: "SB612", airline: "Skybridge", registration: "X-SKYB", type: "E75L", category: "A3", heading: 175, offset: 0.48, altitude: 9_200, knots: 270, phase: 0.55, climb: -1200),
        .init(callsign: "MD31", airline: "Meridian Air", registration: "X-MDNB", type: "B77W", category: "A5", heading: 95, offset: -0.52, altitude: 34_000, knots: 495, phase: 0.70),
        .init(callsign: "PO905", airline: "Polaris Cargo", registration: "X-PLRS", type: "B748", category: "A5", heading: 20, offset: 0.66, altitude: 31_000, knots: 470, phase: 0.30),
        .init(callsign: "X-LARK", airline: "", registration: "X-LARK", type: "C172", category: "A1", heading: 130, offset: -0.30, altitude: 2_400, knots: 105, phase: 0.48),
        .init(callsign: "X-HOVR", airline: "", registration: "X-HOVR", type: "EC35", category: "A7", heading: 280, offset: 0.18, altitude: 1_100, knots: 118, phase: 0.60),
    ]

    static func airline(for a: Aircraft) -> String? {
        templates.first { $0.registration == a.registration }.flatMap { $0.airline.isEmpty ? nil : $0.airline }
    }

    /// Familiar airports on every continent, so sample routes look like real ones.
    private static let hubCodes: Set<String> = [
        "ATL", "LAX", "ORD", "DFW", "DEN", "JFK", "SFO", "SEA", "LAS", "MCO", "MIA", "BOS", "IAH", "PHX", "MSP", "DTW", "CLT", "SLC", "YYZ", "YVR", "YUL",
        "MEX", "BOG", "LIM", "SCL", "GRU", "EZE", "PTY", "SJU", "BDA", "HNL", "ANC", "KEF", "LHR", "CDG", "AMS", "FRA", "MAD", "LIS", "FCO", "ZRH", "CPH", "OSL",
        "HEL", "WAW", "VIE", "ATH", "IST", "CAI", "DXB", "DOH", "JED", "NBO", "ADD", "JNB", "CPT", "LOS", "CMN", "DKR", "DEL", "BOM", "BLR", "HYD", "MAA", "CCU",
        "CMB", "KTM", "DAC", "BKK", "SIN", "KUL", "CGK", "MNL", "HKG", "TPE", "PVG", "PEK", "CAN", "ICN", "HND", "KIX", "SYD", "MEL", "BNE", "PER", "ADL", "AKL", "CHC", "NAN",
    ]

    private let legs: [String: FlightRoute]
    let center: Coordinate

    init(center: Coordinate, reference: ReferenceData = .shared) {
        self.center = center
        let hubs = reference.airports.filter { Self.hubCodes.contains($0.iata ?? "") }
        func hub(_ bearing: Double, _ range: ClosedRange<Double>) -> Airport? {
            hubs.filter { range.contains($0.coordinate.distance(to: center) / 1000) }
                .min { Coordinate.angularDifference(center.bearing(to: $0.coordinate), bearing)
                    < Coordinate.angularDifference(center.bearing(to: $1.coordinate), bearing) }
        }
        var legs: [String: FlightRoute] = [:]
        for t in Self.templates where !t.airline.isEmpty {
            let reach: ClosedRange<Double> = t.category == "A5" ? 900...7000 : 250...1800
            if let to = hub(t.heading, reach), let from = hub(t.heading + 180, reach), from != to {
                legs["demo-" + t.registration] = FlightRoute(origin: from, destination: to)
            }
        }
        self.legs = legs
    }

    func aircraft(radius: Double, at date: Date = Date()) -> [Aircraft] {
        Self.templates.map { t in
            let id = "demo-" + t.registration
            let heading = legs[id].map { center.bearing(to: $0.destination.coordinate) } ?? t.heading
            let speed = t.knots * Units.metresPerSecondPerKnot
            let period = 2.4 * radius / speed
            let cycle = (date.timeIntervalSinceReferenceDate / period + t.phase).truncatingRemainder(dividingBy: 1)
            let closest = center.moved(bearing: heading + 90, metres: t.offset * radius)
            let position = closest.moved(bearing: heading, metres: (cycle - 0.5) * period * speed)
            var a = Aircraft(id: id, callsign: t.callsign, registration: t.registration, typeCode: t.type, category: t.category,
                            coordinate: position, altitudeFeet: Int(t.altitude), groundSpeedKnots: t.knots, track: heading,
                            verticalRate: t.climb, positionDate: date)
            let isJet = t.category == "A5" || t.category == "A3"
            a.squawk = isJet ? "4271" : "1200"
            a.heading = heading + 2
            a.year = "2021"
            a.sourceType = "adsb_icao"
            if isJet {
                a.mach = t.knots / 585
                a.trueAirspeed = t.knots + 12
                a.indicatedAirspeed = t.altitude > 20_000 ? 268 : 250
                a.selectedAltitude = t.climb == 0 ? Int(t.altitude) : t.climb > 0 ? 34_000 : 4_000
                a.selectedHeading = heading
                a.altimeterSetting = 1013.2
                a.autopilotModes = ["autopilot", "vnav", "lnav", "tcas"]
                a.windDirection = 285; a.windSpeed = 64; a.outsideTemperature = 15 - t.altitude / 1000 * 1.98
                a.geometricAltitude = Int(t.altitude) + 350
            }
            return a
        }
    }

    /// A plausible history for the sample flight, so its charts have something to show.
    func trace(for a: Aircraft, now: Date = Date()) -> FlightTrace? {
        guard let route = legs[a.id], let top = a.altitudeFeet, let knots = a.groundSpeedKnots else { return nil }
        let start = route.origin.coordinate, flown = start.distance(to: a.coordinate), bearing = start.bearing(to: a.coordinate)
        let seconds = flown / (knots * Units.metresPerSecondPerKnot)
        let climbed = Double((a.verticalRate ?? 0) < 0 ? 33_000 : top)
        let points = (0...120).map { i -> TracePoint in
            let k = Double(i) / 120, t = k * seconds
            var altitude = min(climbed, t / 60 * 1900)
            if (a.verticalRate ?? 0) < 0 { altitude = min(altitude, Double(top) + (seconds - t) / 60 * 1200) }
            if i == 120 { altitude = Double(top) }
            return TracePoint(date: now.addingTimeInterval(t - seconds), coordinate: start.moved(bearing: bearing, metres: flown * k),
                              altitudeFeet: Int(altitude), onGround: i == 0, groundSpeedKnots: i == 0 ? 140 : min(knots, 160 + altitude / 60))
        }
        return FlightTrace(points: points, departure: route.origin, departureTime: points.first?.date)
    }

    func route(for a: Aircraft) -> FlightRoute? { legs[a.id] }
}
