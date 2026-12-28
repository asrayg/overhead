import Foundation

/// The App Store copy is public, so it uses only sources whose terms cover that: adsb.lol for flights (ODbL 1.0) and
/// no embedded photos. Built with OVERHEAD_FLAGS=OPEN_DATA. Other copies are for personal use and add adsb.fi.
enum Edition {
    #if OPEN_DATA
    static let isOpenData = true
    #else
    static let isOpenData = false
    #endif
}

enum FeedError: Error, Equatable {
    case offline
    case rateLimited(retryAfter: TimeInterval?)
    case server(Int)
    case badResponse
    case noProviderAvailable
}

struct SkyReport: Sendable {
    var aircraft: [Aircraft]
    var source: String
    var date: Date
}

protocol AircraftProvider: Sendable {
    var name: String { get }
    func aircraft(around c: Coordinate, radius metres: Double) async throws -> [Aircraft]
}

struct HTTPClient: Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    var transport: Transport

    static let live: HTTPClient = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.waitsForConnectivity = false
        c.httpAdditionalHeaders = ["User-Agent": "Overhead/1.0 (macOS)", "Accept": "application/json"]
        let session = URLSession(configuration: c)
        return HTTPClient { try await session.data(for: $0) }
    }()

    func get(_ url: URL) async throws -> Data {
        let data: Data, response: URLResponse
        do { (data, response) = try await transport(URLRequest(url: url)) } catch is CancellationError {
            throw CancellationError()
        } catch let e as URLError where e.code == .cancelled {
            throw CancellationError()
        } catch { throw FeedError.offline }
        guard let http = response as? HTTPURLResponse else { throw FeedError.badResponse }
        switch http.statusCode {
        case 200..<300: return data
        case 429: throw FeedError.rateLimited(retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init))
        default: throw FeedError.server(http.statusCode)
        }
    }
}

/// Spaces out requests to one host so that every part of the app together stays under its rate limit.
actor RequestGate {
    static let adsbFi = RequestGate(spacing: 1.1)      // published limit: 1 per second
    private let spacing: TimeInterval
    private var next = Date.distantPast
    init(spacing: TimeInterval) { self.spacing = spacing }

    func wait() async throws {
        let slot = max(Date(), next)
        next = slot.addingTimeInterval(spacing)
        let delay = slot.timeIntervalSinceNow
        if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
    }
}

/// A request budget over 24 hours, remembered across launches.
actor DailyAllowance {
    /// UserDefaults is documented as thread-safe but not annotated so.
    struct Store: @unchecked Sendable { var defaults: UserDefaults; var key: String }

    /// adsb.lol permits 500 a day without a key. Staying lower leaves headroom for other software on the network.
    static let adsbLol = DailyAllowance(limit: 400, store: Store(defaults: .standard, key: "quota.adsb.lol"))

    /// The widget runs on its own, so it has its own small share.
    static let widget = DailyAllowance(limit: 60, store: Store(defaults: .standard, key: "quota.adsb.lol"))

    private let limit: Int
    private let store: Store?
    private var start: Date
    private var used: Int

    init(limit: Int, store: Store? = nil) {
        self.limit = limit
        self.store = store
        let saved = store.flatMap { $0.defaults.array(forKey: $0.key) as? [Double] } ?? []
        start = saved.count == 2 ? Date(timeIntervalSince1970: saved[0]) : .distantPast
        used = saved.count == 2 ? Int(saved[1]) : 0
    }

    func take(_ now: Date = Date()) -> Bool {
        roll(to: now)
        guard used < limit else { return false }
        used += 1
        save()
        return true
    }

    /// How long to wait before the next routine request so the budget lasts all day. While someone is looking
    /// it spends faster, but always keeps enough back for an update every ten minutes.
    func pace(watching: Bool, now: Date = Date()) -> TimeInterval {
        roll(to: now)
        let left = start.addingTimeInterval(86_400).timeIntervalSince(now), requests = Double(limit - used)
        guard requests > 0 else { return min(max(left, 60), 1800) }
        if watching, requests > left / 600 { return 30 }
        return max(300, left / requests)
    }

    /// adsb.lol counts in fixed 24-hour buckets aligned to the Unix epoch.
    private func roll(to now: Date) {
        let day = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400)
        if day != start { start = day; used = 0 }
    }

    /// For a request that never reached the server.
    func refund() { used = max(0, used - 1); save() }

    private func save() { store?.defaults.set([start.timeIntervalSince1970, Double(used)], forKey: store!.key) }
}

/// Community ADS-B networks. Both speak the same JSON; only the address differs.
struct CommunityFeed: AircraftProvider {
    var name: String
    var url: @Sendable (_ lat: String, _ lon: String, _ nauticalMiles: Int) -> URL
    var http: HTTPClient = .live
    var gate: RequestGate?

    #if !OPEN_DATA
    /// Public limit 1 request/second. Personal, non-commercial use with attribution.
    static func adsbFi(_ http: HTTPClient = .live, gate: RequestGate? = nil) -> CommunityFeed {
        CommunityFeed(name: "adsb.fi", url: { URL(string: "https://opendata.adsb.fi/api/v3/lat/\($0)/lon/\($1)/dist/\($2)")! }, http: http, gate: gate)
    }
    #endif

    /// Keyless limit 500 requests/day per IP. Data under ODbL 1.0.
    static func adsbLol(_ http: HTTPClient = .live) -> CommunityFeed {
        CommunityFeed(name: "adsb.lol", url: { URL(string: "https://api.adsb.lol/v2/point/\($0)/\($1)/\($2)")! }, http: http)
    }

    func aircraft(around c: Coordinate, radius metres: Double) async throws -> [Aircraft] {
        // Two decimals (about 1 km) is all a provider needs to know about where someone lives;
        // the extra nautical mile covers the rounding.
        let lat = String(format: "%.2f", c.latitude), lon = String(format: "%.2f", c.longitude)
        let nm = Int((metres / Units.metresPerNauticalMile).rounded(.up)) + 1
        try await gate?.wait()
        return try ADSBFeed.parse(try await http.get(url(lat, lon, min(nm, 250))))
    }
}

/// Tries each provider in order, resting any that fail and never exceeding a daily allowance.
actor ProviderChain {
    struct Link {
        var provider: AircraftProvider
        var allowance: DailyAllowance?
        var failures = 0
        var restUntil = Date.distantPast

        init(_ provider: AircraftProvider, allowance: DailyAllowance? = nil) {
            self.provider = provider
            self.allowance = allowance
        }
    }

    private var links: [Link]

    init(_ links: [Link]) { self.links = links }

    static func standard() -> ProviderChain {
        #if OPEN_DATA
        ProviderChain([Link(CommunityFeed.adsbLol(), allowance: .adsbLol)])
        #else
        ProviderChain([Link(CommunityFeed.adsbFi(gate: .adsbFi)), Link(CommunityFeed.adsbLol(), allowance: .adsbLol)])
        #endif
    }

    func fetch(around c: Coordinate, radius: Double, now: Date = Date()) async throws -> SkyReport {
        var lastError: Error = FeedError.noProviderAvailable
        for i in links.indices where links[i].restUntil <= now {
            if let allowance = links[i].allowance, await !allowance.take(now) { continue }
            do {
                let list = try await links[i].provider.aircraft(around: c, radius: radius)
                links[i].failures = 0
                return SkyReport(aircraft: list, source: links[i].provider.name, date: Date())
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                if error as? FeedError == .offline { await links[i].allowance?.refund() }
                rest(i, after: error, now)
            }
        }
        throw lastError
    }

    private func rest(_ i: Int, after error: Error, _ now: Date) {
        switch error {
        case FeedError.offline:
            break       // lost connectivity simply retries on the normal schedule
        case FeedError.rateLimited(let retry):
            links[i].failures = links[i].failures + 1
            links[i].restUntil = now.addingTimeInterval(max(retry ?? 0, backoff(links[i].failures)))
        default:
            links[i].failures = links[i].failures + 1
            links[i].restUntil = now.addingTimeInterval(backoff(links[i].failures))
        }
    }

    private func backoff(_ n: Int) -> TimeInterval { min(900, 30 * pow(2, Double(min(n, 6) - 1))) }
}
