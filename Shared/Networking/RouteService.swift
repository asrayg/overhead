import Foundation

/// Looks up origin and destination by callsign in adsb.lol's copy of the CC0 VRS route files.
/// The host throttles bursts, so lookups are serial, spaced out and cached on disk.
actor RouteService {
    struct Entry: Codable {
        var stops: [Airport]      // empty: looked up, nothing known
        var date: Date
    }

    private let http: HTTPClient
    private let cacheURL: URL?
    private let spacing: TimeInterval
    private var cache: [String: Entry]
    private var nextRequest = Date.distantPast

    init(http: HTTPClient = .live, cacheURL: URL? = RouteService.defaultCacheURL, spacing: TimeInterval = 2) {
        self.http = http
        self.cacheURL = cacheURL
        self.spacing = spacing
        cache = Self.load(cacheURL)
    }

    private static func load(_ url: URL?) -> [String: Entry] {
        guard let url, let d = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode([String: Entry].self, from: d) else { return [:] }
        return saved.filter { isFresh($0.value, Date()) }
    }

    static var defaultCacheURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("routes.json")
    }

    /// Known stops for a callsign; nil if the lookup could not be completed right now.
    func stops(for callsign: String) async -> [Airport]? {
        let key = callsign.uppercased()
        guard Self.isAirlineCallsign(key) else { return [] }
        if let hit = cache[key], Self.isFresh(hit, Date()) { return hit.stops }
        guard Date() >= nextRequest else { return nil }
        nextRequest = Date().addingTimeInterval(spacing)
        let url = URL(string: "https://vrs-standing-data.adsb.lol/routes/\(key.prefix(2))/\(key).json")!
        do {
            store(key, try Self.parse(try await http.get(url)))
        } catch FeedError.server(404) {
            store(key, [])
        } catch FeedError.rateLimited(let retry) {
            nextRequest = Date().addingTimeInterval(max(retry ?? 0, 60))
            return nil
        } catch {
            nextRequest = Date().addingTimeInterval(max(spacing, 15))
            return nil
        }
        return cache[key]?.stops
    }

    private func store(_ key: String, _ stops: [Airport]) {
        cache[key] = Entry(stops: stops, date: Date())
        if cache.count > 2000 { cache = cache.filter { Self.isFresh($0.value, Date()) } }
        if let cacheURL, let d = try? JSONEncoder().encode(cache) { try? d.write(to: cacheURL, options: .atomic) }
    }

    private static func isFresh(_ e: Entry, _ now: Date) -> Bool {
        now.timeIntervalSince(e.date) < (e.stops.isEmpty ? 6 : 24) * 3600
    }

    /// Three letters then a digit: everything else is a registration or a military callsign with no public route.
    static func isAirlineCallsign(_ s: String) -> Bool {
        s.range(of: "^[A-Z]{3}[0-9][0-9A-Z]{0,4}$", options: .regularExpression) != nil
    }

    static func parse(_ data: Data) throws -> [Airport] {
        struct File: Decodable {
            struct Stop: Decodable { var name: String; var icao: String; var iata: String?; var location: String?; var lat, lon: Double }
            var _airports: [Stop]
        }
        return try JSONDecoder().decode(File.self, from: data)._airports.map {
            Airport(icao: $0.icao, iata: $0.iata?.isEmpty == false ? $0.iata : nil, name: $0.name, city: $0.location,
                    coordinate: Coordinate(latitude: $0.lat, longitude: $0.lon))
        }
    }
}
