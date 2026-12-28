import Foundation

/// Parser for the readsb / ADSBexchange-v2 JSON format used by both adsb.fi and adsb.lol.
enum ADSBFeed {
    static func parse(_ data: Data, receivedAt now: Date = Date()) throws -> [Aircraft] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard let list = response.ac ?? response.aircraft else { throw FeedError.badResponse }
        return list.compactMap { $0.value?.aircraft(receivedAt: now) }
    }

    private struct Response: Decodable {
        var ac: [Lossy]?
        var aircraft: [Lossy]?
    }

    /// One malformed record must not discard the whole sky.
    private struct Lossy: Decodable {
        var value: Record?
        init(from decoder: Decoder) throws { value = try? Record(from: decoder) }
    }

    private enum Altitude: Decodable {
        case feet(Double), ground
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let v = try? c.decode(Double.self) { self = .feet(v); return }
            guard try c.decode(String.self) == "ground" else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unknown altitude")
            }
            self = .ground
        }
    }

    private struct Record: Decodable {
        var hex: String
        var flight, r, t, desc, category: String?
        var lat, lon: Double?
        var alt_baro: Altitude?
        var alt_geom, gs, track, true_heading, mag_heading, baro_rate, geom_rate, seen_pos: Double?
        var squawk, emergency, year, ownOp, type: String?
        var ias, tas, mach, roll, nav_altitude_mcp, nav_heading, nav_qnh, wd, ws, oat, rssi: Double?
        var nav_modes: [String]?
        var dbFlags: Int?

        func aircraft(receivedAt now: Date) -> Aircraft? {
            guard let lat, let lon else { return nil }
            let c = Coordinate(latitude: lat, longitude: lon)
            guard c.isValid else { return nil }
            var altitude: Int?, ground = false
            switch alt_baro {
            case .feet(let v): altitude = Int(v)
            case .ground: ground = true
            case nil: altitude = alt_geom.map { Int($0) }
            }
            var a = Aircraft(
                id: hex.lowercased(), callsign: flight.clean, registration: r.clean, typeCode: t.clean,
                typeDescription: desc.clean, category: category.clean, coordinate: c,
                altitudeFeet: altitude, onGround: ground, groundSpeedKnots: gs,
                track: track ?? true_heading, verticalRate: (baro_rate ?? geom_rate).map { Int($0) },
                positionDate: now.addingTimeInterval(-(seen_pos ?? 0)))
            a.squawk = squawk.clean
            a.emergency = emergency.clean == "none" ? nil : emergency.clean
            a.geometricAltitude = alt_geom.map { Int($0) }
            a.indicatedAirspeed = ias; a.trueAirspeed = tas; a.mach = mach; a.roll = roll
            a.heading = true_heading ?? mag_heading
            a.selectedAltitude = nav_altitude_mcp.map { Int($0) }; a.selectedHeading = nav_heading; a.altimeterSetting = nav_qnh
            a.autopilotModes = nav_modes?.isEmpty == false ? nav_modes : nil
            a.windDirection = wd; a.windSpeed = ws; a.outsideTemperature = oat
            a.flags = dbFlags; a.year = year.clean; a.owner = ownOp.clean; a.sourceType = type.clean; a.signal = rssi
            return a
        }
    }
}

private extension Optional where Wrapped == String {
    /// Trims padding; feeds use "@@@@" for a blank callsign.
    var clean: String? {
        guard let s = self?.trimmingCharacters(in: .whitespaces), !s.isEmpty, !s.hasPrefix("@") else { return nil }
        return s
    }
}
