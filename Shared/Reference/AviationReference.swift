import Foundation

struct Runway: Hashable, Sendable {
    var low: String
    var high: String
    var lengthFeet: Int
    var surface: String?
    var heading: Double?
    var lowEnd: Coordinate?
    var highEnd: Coordinate?
}

struct TypeInfo: Hashable, Sendable {
    var name: String
    var engines: String?
    var wake: String?
}

/// Deeper tables that only the detail screens need, loaded the first time one opens.
final class AviationReference: Sendable {
    static let shared = AviationReference(bundle: Bundle(for: Token.self))
    private final class Token {}

    let runways: [String: [Runway]]
    let types: [String: TypeInfo]
    let elevations: [String: Int]

    init(bundle: Bundle) {
        var runways: [String: [Runway]] = [:]
        for f in ReferenceData.rows("runways", bundle) where f.count == 10 {
            func end(_ i: Int) -> Coordinate? {
                guard let lat = Double(f[i]), let lon = Double(f[i + 1]) else { return nil }
                return Coordinate(latitude: lat, longitude: lon)
            }
            let a = end(6), b = end(8)
            let heading = Double(f[5]) ?? a.flatMap { a in b.map { a.bearing(to: $0) } } ?? Double(f[1].filter(\.isNumber)).map { $0 * 10 }
            runways[f[0], default: []].append(Runway(low: f[1], high: f[2], lengthFeet: Int(f[3]) ?? 0, surface: Self.surface(f[4]),
                                                     heading: heading, lowEnd: a, highEnd: b))
        }
        self.runways = runways
        var types: [String: TypeInfo] = [:]
        for f in ReferenceData.rows("types", bundle) where f.count == 6 {
            types[f[0]] = TypeInfo(name: f[1], engines: Self.engines(f[2], f[3]), wake: Self.wake[f[5]])
        }
        self.types = types
        elevations = Dictionary(ReferenceData.rows("elevations", bundle).compactMap { f in
            f.count == 2 ? Int(f[1]).map { (f[0], $0) } : nil
        }, uniquingKeysWith: { a, _ in a })
    }

    private static let wake = ["L": "Light", "M": "Medium", "H": "Heavy", "J": "Super", "L/M": "Light to medium"]

    private static func engines(_ count: String, _ kind: String) -> String? {
        guard let n = Int(count), let name = ["J": "jet", "T": "turbine", "P": "piston", "E": "electric motor"][kind] else { return nil }
        return n == 1 ? "1 \(name)" : kind == "E" ? "\(n) electric motors" : "\(n) \(name)s"
    }

    private static func surface(_ raw: String) -> String? {
        let s = raw.uppercased()
        for (key, name) in [("ASP", "Asphalt"), ("CON", "Concrete"), ("PEM", "Concrete and asphalt"), ("TURF", "Grass"), ("GR", "Grass or gravel"), ("GVL", "Gravel"), ("WATER", "Water")]
        where s.hasPrefix(key) { return name }
        return nil
    }

    /// The airport an aircraft is at, judged from position and height.
    static func airport(at c: Coordinate, altitudeFeet: Int?, onGround: Bool) -> Airport? {
        guard let near = ReferenceData.shared.airports(near: c, within: 9_000).min(by: { $0.coordinate.distance(to: c) < $1.coordinate.distance(to: c) }) else { return nil }
        if onGround { return near }
        guard let altitudeFeet else { return nil }
        return altitudeFeet - (shared.elevations[near.icao] ?? 0) < 3000 ? near : nil
    }
}

/// How controllers address the airline on the radio.
enum Telephony {
    static let names: [String: String] = [
        "UAL": "United", "DAL": "Delta", "AAL": "American", "SWA": "Southwest", "JBU": "JetBlue", "ASA": "Alaska", "NKS": "Spirit Wings",
        "FFT": "Frontier Flight", "RPA": "Brickyard", "EDV": "Endeavor", "SKW": "SkyWest", "ENY": "Envoy", "JIA": "Blue Streak", "PDT": "Piedmont",
        "ASH": "Air Shuttle", "GJS": "Lindbergh", "AAY": "Allegiant", "HAL": "Hawaiian", "SCX": "Sun Country", "MXY": "Moxy", "BAW": "Speedbird",
        "VIR": "Virgin", "DLH": "Lufthansa", "AFR": "Airfrans", "KLM": "KLM", "ACA": "Air Canada", "JZA": "Jazz", "WJA": "WestJet", "POE": "Porter",
        "TSC": "Air Transat", "UAE": "Emirates", "QTR": "Qatari", "ETD": "Etihad", "SIA": "Singapore", "CPA": "Cathay", "QFA": "Qantas",
        "ANZ": "New Zealand", "JAL": "Japanair", "ANA": "All Nippon", "KAL": "Koreanair", "AAR": "Asiana", "CCA": "Air China", "CES": "China Eastern",
        "CSN": "China Southern", "CAL": "Dynasty", "EVA": "Eva", "THA": "Thai", "MAS": "Malaysian", "AIC": "Airindia", "IGO": "Ifly", "THY": "Turkish",
        "SVA": "Saudia", "ELY": "Elal", "ETH": "Ethiopian", "EIN": "Shamrock", "IBE": "Iberia", "TAP": "Air Portugal", "SAS": "Scandinavian",
        "FIN": "Finnair", "SWR": "Swiss", "AUA": "Austrian", "RYR": "Ryanair", "ICE": "Iceair", "AMX": "Aeromexico", "VOI": "Volaris", "AVA": "Avianca",
        "CMP": "Copa", "TAM": "Tam", "FDX": "FedEx", "UPS": "UPS", "GTI": "Giant", "ABX": "Abex", "CLX": "Cargolux", "EJA": "Execjet", "LXJ": "Flexjet",
        "CFG": "Condor", "RCH": "Reach",
    ]

    static func spoken(_ callsign: String) -> String? {
        guard let name = names[String(callsign.prefix(3))] else { return nil }
        return "\(name) \(callsign.dropFirst(3))"
    }
}

enum Squawk {
    static func meaning(_ code: String) -> String? {
        switch code {
        case "7500": return "Unlawful interference"
        case "7600": return "Radio failure"
        case "7700": return "General emergency"
        case "1200": return "Visual flight rules, North America"
        case "7000": return "Visual flight rules, Europe"
        case "2000": return "No code assigned yet"
        default: return nil
        }
    }
}

extension Aircraft {
    var isEmergency: Bool { ["7500", "7600", "7700"].contains(squawk ?? "") || emergency != nil }

    var emergencyDescription: String? {
        guard isEmergency else { return nil }
        if let s = squawk, ["7500", "7600", "7700"].contains(s), let m = Squawk.meaning(s) { return "\(m), squawking \(s)" }
        switch emergency {
        case "lifeguard": return "Medical flight"
        case "minfuel": return "Minimum fuel declared"
        case "nordo": return "Radio failure"
        case "unlawful": return "Unlawful interference"
        case "downed": return "Reported down"
        default: return "Emergency declared"
        }
    }

    /// Company, government and airline owners only. A private person's name isn't something this app needs to show.
    var publicOwner: String? {
        guard let owner else { return nil }
        let words = Set(owner.uppercased().split { !$0.isLetter }.map(String.init))
        let organisation: Set = ["INC", "LLC", "CORP", "CORPORATION", "CO", "COMPANY", "LTD", "LIMITED", "LP", "LLP", "PLC", "GMBH", "SA", "AG", "TRUST", "TRUSTEE",
                                 "BANK", "AIR", "AIRLINE", "AIRLINES", "AIRWAYS", "AVIATION", "AERO", "JET", "JETS", "POLICE", "DEPARTMENT", "DEPT", "STATE", "COUNTY",
                                 "CITY", "UNIVERSITY", "ARMY", "NAVY", "FORCE", "GUARD", "GOVERNMENT", "SERVICES", "SERVICE", "LEASING", "CLUB", "SCHOOL", "ACADEMY", "HOSPITAL"]
        return words.isDisjoint(with: organisation) ? nil : owner.capitalized
    }

    var sourceDescription: String? {
        switch sourceType {
        case let s? where s.hasPrefix("adsb"): return "ADS-B, sent by the aircraft"
        case "mlat": return "MLAT, triangulated by receivers"
        case let s? where s.hasPrefix("tisb"): return "TIS-B, relayed from ground radar"
        case let s? where s.hasPrefix("adsr"): return "ADS-R, rebroadcast"
        case "mode_s": return "Mode S"
        default: return nil
        }
    }
}

/// Where to look, and when.
enum SkyGeometry {
    struct Sighting: Equatable {
        var azimuth: Double
        var elevation: Double
        var slantMetres: Double
    }

    struct Approach: Equatable {
        var seconds: Double
        var metres: Double
    }

    static func sighting(of a: Aircraft, at position: Coordinate, from observer: Coordinate) -> Sighting? {
        guard let feet = a.geometricAltitude ?? a.altitudeFeet, !a.onGround else { return nil }
        let ground = observer.distance(to: position)
        // The Earth falls away with distance, which matters near the horizon.
        let height = Double(feet) * Units.metresPerFoot - ground * ground / (2 * Coordinate.earthRadius)
        return Sighting(azimuth: observer.bearing(to: position), elevation: atan2(height, max(ground, 1)).degrees, slantMetres: hypot(ground, height))
    }

    /// Closest point if the aircraft holds its track and speed; nil once it is moving away.
    static func closestApproach(of a: Aircraft, at position: Coordinate, to observer: Coordinate) -> Approach? {
        guard let track = a.track, let knots = a.groundSpeedKnots, knots > 30 else { return nil }
        let distance = observer.distance(to: position), off = (position.bearing(to: observer) - track).radians
        let along = distance * cos(off), seconds = along / (knots * Units.metresPerSecondPerKnot)
        guard seconds > 5, seconds < 1800 else { return nil }
        return Approach(seconds: seconds, metres: abs(distance * sin(off)))
    }
}
