import Foundation

/// Bundled lookup tables: airlines (CC0, VRS standing data) and airports (public domain, OurAirports).
final class ReferenceData: Sendable {
    static let shared = ReferenceData(bundle: Bundle(for: Token.self))
    private final class Token {}

    struct Airline: Sendable, Hashable {
        var icao: String
        var iata: String?
        var name: String
    }

    let airlines: [String: Airline]
    let airports: [Airport]

    init(bundle: Bundle) {
        var lines: [String: Airline] = [:]
        for f in Self.rows("airlines", bundle) where f.count == 3 {
            lines[f[0]] = Airline(icao: f[0], iata: f[1].isEmpty ? nil : f[1], name: f[2])
        }
        airlines = lines
        airports = Self.rows("airports", bundle).compactMap { f in
            guard f.count == 7, let lat = Double(f[4]), let lon = Double(f[5]),
                  let kind = Airport.Kind(rawValue: f[6]) else { return nil }
            return Airport(icao: f[0], iata: f[1].isEmpty ? nil : f[1], name: f[2],
                           city: f[3].isEmpty ? nil : f[3],
                           coordinate: Coordinate(latitude: lat, longitude: lon), kind: kind)
        }
    }

    private static func rows(_ name: String, _ bundle: Bundle) -> [[String]] {
        guard let url = bundle.url(forResource: name, withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map {
            $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        }
    }

    func airports(near c: Coordinate, within metres: Double) -> [Airport] {
        let latSpan = metres / 111_000
        return airports
            .filter { abs($0.coordinate.latitude - c.latitude) < latSpan && $0.coordinate.distance(to: c) < metres }
            .sorted { ($0.rank, $0.coordinate.distance(to: c)) < ($1.rank, $1.coordinate.distance(to: c)) }
    }
}

private extension Airport {
    var rank: Int { kind == .large ? 0 : kind == .medium ? 1 : 2 }
}

/// How a flight should be named, derived from its callsign.
struct FlightIdentity: Equatable {
    /// "BA178" when the callsign clearly encodes a flight number, otherwise the raw callsign or registration.
    var title: String
    var airline: String?

    init(_ a: Aircraft, reference: ReferenceData = .shared) {
        let callsign = a.callsign ?? ""
        let prefix = String(callsign.prefix(3)), suffix = callsign.dropFirst(3)
        let isAirlineStyle = prefix.count == 3 && prefix.allSatisfy { $0.isLetter }
            && suffix.first?.isNumber == true && callsign != a.registration
        guard isAirlineStyle, let line = reference.airlines[prefix] else {
            title = !callsign.isEmpty ? callsign : a.registration ?? "Unidentified"
            airline = nil
            return
        }
        airline = line.name
        // "BAW4K" style callsigns are deliberately not the ticketed number, so don't pretend they are.
        if let iata = line.iata, suffix.allSatisfy(\.isNumber), let n = Int(suffix) {
            title = "\(iata)\(n)"
        } else {
            title = callsign
        }
    }
}

enum AircraftTypes {
    /// Tidy names for the types most often seen; anything else falls back to the feed's own description.
    static let names: [String: String] = [
        "A20N": "Airbus A320neo", "A21N": "Airbus A321neo", "A19N": "Airbus A319neo", "A318": "Airbus A318",
        "A319": "Airbus A319", "A320": "Airbus A320", "A321": "Airbus A321", "A306": "Airbus A300-600",
        "A310": "Airbus A310", "A332": "Airbus A330-200", "A333": "Airbus A330-300", "A338": "Airbus A330-800neo",
        "A339": "Airbus A330-900neo", "A343": "Airbus A340-300", "A346": "Airbus A340-600", "A359": "Airbus A350-900",
        "A35K": "Airbus A350-1000", "A388": "Airbus A380-800", "BCS1": "Airbus A220-100", "BCS3": "Airbus A220-300",
        "B712": "Boeing 717-200", "B733": "Boeing 737-300", "B734": "Boeing 737-400", "B735": "Boeing 737-500",
        "B737": "Boeing 737-700", "B738": "Boeing 737-800", "B739": "Boeing 737-900", "B37M": "Boeing 737 MAX 7",
        "B38M": "Boeing 737 MAX 8", "B39M": "Boeing 737 MAX 9", "B744": "Boeing 747-400", "B748": "Boeing 747-8",
        "B752": "Boeing 757-200", "B753": "Boeing 757-300", "B762": "Boeing 767-200", "B763": "Boeing 767-300",
        "B764": "Boeing 767-400", "B772": "Boeing 777-200", "B77L": "Boeing 777-200LR", "B773": "Boeing 777-300",
        "B77W": "Boeing 777-300ER", "B788": "Boeing 787-8", "B789": "Boeing 787-9", "B78X": "Boeing 787-10",
        "MD11": "McDonnell Douglas MD-11", "E135": "Embraer ERJ-135", "E145": "Embraer ERJ-145", "E170": "Embraer E170",
        "E75S": "Embraer E175", "E75L": "Embraer E175", "E190": "Embraer E190", "E195": "Embraer E195",
        "E290": "Embraer E190-E2", "E295": "Embraer E195-E2", "CRJ2": "Bombardier CRJ200", "CRJ7": "Bombardier CRJ700",
        "CRJ9": "Bombardier CRJ900", "CRJX": "Bombardier CRJ1000", "DH8D": "Dash 8 Q400", "AT72": "ATR 72",
        "AT76": "ATR 72-600", "AT45": "ATR 42-500", "C172": "Cessna 172 Skyhawk", "C182": "Cessna 182 Skylane",
        "C208": "Cessna 208 Caravan", "C152": "Cessna 152", "C56X": "Cessna Citation Excel", "C68A": "Cessna Citation Latitude",
        "C700": "Cessna Citation Longitude", "C750": "Cessna Citation X", "SR20": "Cirrus SR20", "SR22": "Cirrus SR22",
        "S22T": "Cirrus SR22T", "SF50": "Cirrus Vision Jet", "P28A": "Piper Cherokee", "PC12": "Pilatus PC-12",
        "PC24": "Pilatus PC-24", "BE20": "Beechcraft King Air 200", "B350": "Beechcraft King Air 350",
        "E55P": "Embraer Phenom 300", "E50P": "Embraer Phenom 100", "GLF4": "Gulfstream IV", "GLF5": "Gulfstream V",
        "GLF6": "Gulfstream G650", "GLEX": "Bombardier Global Express", "CL30": "Bombardier Challenger 300",
        "CL35": "Bombardier Challenger 350", "CL60": "Bombardier Challenger 600", "LJ45": "Learjet 45",
        "R22": "Robinson R22", "R44": "Robinson R44", "R66": "Robinson R66", "B06": "Bell 206 JetRanger",
        "B407": "Bell 407", "B429": "Bell 429", "EC35": "Airbus H135", "EC45": "Airbus H145", "AS50": "Airbus H125",
        "A139": "Leonardo AW139", "S76": "Sikorsky S-76", "H60": "Sikorsky Black Hawk", "C130": "Lockheed C-130 Hercules",
        "C30J": "Lockheed C-130J", "C17": "Boeing C-17 Globemaster III", "K35R": "Boeing KC-135 Stratotanker",
    ]
}

extension Aircraft {
    var modelName: String? {
        if let code = typeCode, let name = AircraftTypes.names[code] { return name }
        if let d = typeDescription, !d.isEmpty { return d }
        return typeCode
    }
}
