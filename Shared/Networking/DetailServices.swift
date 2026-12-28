import Foundation

struct TracePoint: Equatable, Sendable {
    var date: Date
    var coordinate: Coordinate
    var altitudeFeet: Int?
    var onGround: Bool
    var groundSpeedKnots: Double?
}

/// The recorded path of the current flight.
struct FlightTrace: Equatable, Sendable {
    var points: [TracePoint]
    /// Worked out from where the track began, independent of any route database.
    var departure: Airport?
    var departureTime: Date?

    /// readsb trace rows: [seconds, lat, lon, altitude|"ground"|null, speed, track, flags, ...]; flag 2 starts a new leg.
    static func parse(_ data: Data) throws -> FlightTrace {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let start = root["timestamp"] as? Double, let rows = root["trace"] as? [[Any]] else { throw FeedError.badResponse }
        var all: [TracePoint] = [], starts = [0]
        for r in rows where r.count >= 7 {
            guard let t = r[0] as? Double, let lat = r[1] as? Double, let lon = r[2] as? Double else { continue }
            let ground = r[3] as? String == "ground"
            if ((r[6] as? Int) ?? 0) & 2 != 0 { starts.append(all.count) }
            // Leaving the ground also begins a flight; keep the last point on the runway.
            if let last = all.last, last.onGround, !ground { starts.append(all.count - 1) }
            // Out of coverage for a long time yet hardly any further on: it landed somewhere receivers couldn't see.
            let here = Coordinate(latitude: lat, longitude: lon), when = Date(timeIntervalSince1970: start + t)
            if let last = all.last, when.timeIntervalSince(last.date) > 1800,
               last.coordinate.distance(to: here) / when.timeIntervalSince(last.date) < 60 { starts.append(all.count) }
            all.append(TracePoint(date: when, coordinate: here,
                                  altitudeFeet: ground ? nil : (r[3] as? Double).map { Int($0) }, onGround: ground, groundSpeedKnots: r[4] as? Double))
        }
        // Parking also starts a "leg", so take the latest one that actually left the ground.
        starts = Array(Set(starts)).sorted()
        let legs = starts.enumerated().map { i, from in all[from..<(i + 1 < starts.count ? starts[i + 1] : all.count)] }
        // Time parked before and after isn't part of the flight; keep one point on each runway.
        let whole = Array(legs.last { $0.contains { !$0.onGround } } ?? [])
        let up = whole.firstIndex { !$0.onGround } ?? 0, down = whole.lastIndex { !$0.onGround } ?? 0
        let leg = whole.isEmpty ? [] : Array(whole[max(0, up - 1)...min(whole.count - 1, down + 1)])
        let first = leg.first
        let departure = first.flatMap { AviationReference.airport(at: $0.coordinate, altitudeFeet: $0.altitudeFeet, onGround: $0.onGround) }
        let step = max(1, leg.count / 400)
        var thinned = leg.enumerated().filter { $0.offset % step == 0 }.map(\.element)
        if let last = leg.last, thinned.last != last { thinned.append(last) }
        return FlightTrace(points: thinned, departure: departure, departureTime: departure == nil ? nil : first?.date)
    }
}

struct AircraftPhoto: Equatable, Sendable {
    var image: URL
    var page: URL
    var photographer: String

    static func parse(_ data: Data) -> AircraftPhoto? {
        struct Reply: Decodable { struct Item: Decodable { var image, link: String; var photographer: String? }; var data: [Item]? }
        guard let item = (try? JSONDecoder().decode(Reply.self, from: data))?.data?.first,
              let image = URL(string: item.image), let page = URL(string: item.link), image.scheme == "https", page.scheme == "https" else { return nil }
        return AircraftPhoto(image: image, page: page, photographer: item.photographer ?? "Unknown photographer")
    }
}

struct AirportWeather: Equatable, Sendable {
    var observed: Date
    var raw: String
    var forecast: String?
    var windDirection: Double?      // nil when calm or variable
    var windKnots: Double?
    var gustKnots: Double?
    var visibility: String?
    var temperature: Double?
    var dewPoint: Double?
    var pressure: Double?           // hPa
    var ceilingFeet: Int?
    var category: String?

    static func parse(_ data: Data) throws -> AirportWeather? {
        if data.isEmpty { return nil }
        guard let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw FeedError.badResponse }
        guard let m = list.first, let raw = m["rawOb"] as? String, let time = m["obsTime"] as? Double else { return nil }
        func number(_ k: String) -> Double? { m[k] as? Double }
        let ceiling = (m["clouds"] as? [[String: Any]])?.filter { ["BKN", "OVC", "OVX"].contains($0["cover"] as? String ?? "") }
            .compactMap { $0["base"] as? Int }.min()
        return AirportWeather(observed: Date(timeIntervalSince1970: time), raw: raw, forecast: m["rawTaf"] as? String,
                              windDirection: number("wspd") == 0 ? nil : number("wdir"), windKnots: number("wspd"), gustKnots: number("wgst"),
                              visibility: (m["visib"] as? String) ?? number("visib").map { String(format: "%g", $0) }, temperature: number("temp"),
                              dewPoint: number("dewp"), pressure: number("altim"), ceilingFeet: ceiling, category: m["fltCat"] as? String)
    }

    struct RunwayWind: Equatable { var end: String; var head: Double; var cross: Double }

    /// The end of a runway that faces the wind.
    func favoured(_ r: Runway) -> RunwayWind? {
        guard let from = windDirection, let knots = windKnots, let heading = r.heading else { return nil }
        let head = knots * cos((from - heading).radians), cross = abs(knots * sin((from - heading).radians))
        return head >= 0 ? RunwayWind(end: r.low, head: head, cross: cross) : RunwayWind(end: r.high, head: -head, cross: cross)
    }
}

/// On-demand lookups behind the detail screens. Everything is cached and nothing here is polled.
actor DetailService {
    private let http: HTTPClient
    private let gate: RequestGate?
    private let allowance: DailyAllowance?
    private var photos: [String: AircraftPhoto?] = [:]
    private var traces: [String: (Date, FlightTrace)] = [:]
    private var weather: [String: (Date, AirportWeather?)] = [:]

    init(http: HTTPClient = .live, gate: RequestGate? = .adsbFi, allowance: DailyAllowance? = .adsbLol) {
        self.http = http; self.gate = gate; self.allowance = allowance
    }

    private static func isHex(_ s: String) -> Bool { s.range(of: "^[0-9a-f]{6}$", options: .regularExpression) != nil }

    func photo(hex: String) async -> AircraftPhoto? {
        guard !Edition.isOpenData, Self.isHex(hex) else { return nil }
        if let hit = photos[hex] { return hit }
        guard let d = try? await http.get(URL(string: "https://airport-data.com/api/ac_thumb.json?m=\(hex.uppercased())&n=1")!) else { return nil }
        let p = AircraftPhoto.parse(d)
        photos[hex] = .some(p)
        return p
    }

    func trace(hex: String) async -> FlightTrace? {
        guard Self.isHex(hex) else { return nil }
        if let hit = traces[hex], Date().timeIntervalSince(hit.0) < 300 { return hit.1 }
        if let allowance, await !allowance.take() { return nil }
        guard let d = try? await http.get(URL(string: "https://api.adsb.lol/1/trace/full/\(hex)")!), let t = try? FlightTrace.parse(d) else { return nil }
        if traces.count > 30 { traces = traces.filter { Date().timeIntervalSince($0.value.0) < 300 } }
        traces[hex] = (Date(), t)
        return t
    }

    func weather(icao: String) async throws -> AirportWeather? {
        guard icao.range(of: "^[A-Z0-9]{4}$", options: .regularExpression) != nil else { return nil }
        if let hit = weather[icao], Date().timeIntervalSince(hit.0) < 600 { return hit.1 }
        let w = try AirportWeather.parse(try await http.get(URL(string: "https://aviationweather.gov/api/data/metar?ids=\(icao)&format=json&taf=true")!))
        weather[icao] = (Date(), w)
        return w
    }

    enum Query: Equatable {
        case hex(String), registration(String), callsign(String), squawk(String), military

        var path: String {
            switch self {
            case .hex(let s): return "hex/\(s)"
            case .registration(let s): return "registration/\(s)"
            case .callsign(let s): return "callsign/\(s)"
            case .squawk(let s): return "sqk/\(s)"
            case .military: return "mil"
            }
        }
    }

    #if OPEN_DATA
    private static let search = "https://api.adsb.lol/v2/"
    #else
    private static let search = "https://opendata.adsb.fi/api/v2/"
    #endif

    /// Worldwide search. Only aircraft with a known position come back.
    func find(_ q: Query) async throws -> [Aircraft] {
        guard let path = q.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: Self.search + path) else { return [] }
        if Edition.isOpenData {
            if let allowance, await !allowance.take() { throw FeedError.noProviderAvailable }
        } else { try await gate?.wait() }
        do { return try ADSBFeed.parse(try await http.get(url)) } catch FeedError.server(404) { return [] }
    }

    /// Turns what someone types into lookups, most likely first. "BA178" is tried as every airline that uses BA.
    static func queries(for text: String, reference: ReferenceData = .shared) -> [Query] {
        let s = text.uppercased().filter { !$0.isWhitespace }
        guard (2...10).contains(s.count), s.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return [] }
        var out: [Query] = []
        if let n = Int(s.dropFirst(2)), s.count > 2, !RouteService.isAirlineCallsign(s) {
            let code = String(s.prefix(2))
            let lines = reference.airlines.values.filter { $0.iata == code }.map(\.icao)
                .sorted { (Telephony.names[$0] == nil ? 1 : 0, $0) < (Telephony.names[$1] == nil ? 1 : 0, $1) }
            out += lines.prefix(3).map { .callsign("\($0)\(n)") }
        }
        if s.contains("-") || s.range(of: "^N[0-9]", options: .regularExpression) != nil { out.append(.registration(s)) }
        if s.range(of: "^[0-9A-F]{6}$", options: .regularExpression) != nil { out.append(.hex(s.lowercased())) }
        if !s.contains("-") { out.append(.callsign(s)) }
        if !out.contains(.registration(s)), s.count >= 4 { out.append(.registration(s)) }
        return out
    }
}
