import Foundation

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

/// Community ADS-B networks. Both speak the same JSON; only the address differs.
struct CommunityFeed: AircraftProvider {
    var name: String
    var url: @Sendable (_ lat: String, _ lon: String, _ nauticalMiles: Int) -> URL
    var http: HTTPClient = .live

    /// Public limit 1 request/second. Personal, non-commercial use with attribution.
    static func adsbFi(_ http: HTTPClient = .live) -> CommunityFeed {
        CommunityFeed(name: "adsb.fi", url: { URL(string: "https://opendata.adsb.fi/api/v3/lat/\($0)/lon/\($1)/dist/\($2)")! }, http: http)
    }

    /// Keyless limit 500 requests/day per IP. Data under ODbL 1.0.
    static func adsbLol(_ http: HTTPClient = .live) -> CommunityFeed {
        CommunityFeed(name: "adsb.lol", url: { URL(string: "https://api.adsb.lol/v2/point/\($0)/\($1)/\($2)")! }, http: http)
    }

    func aircraft(around c: Coordinate, radius metres: Double) async throws -> [Aircraft] {
        // Two decimals (about 1 km) is all a provider needs to know about where someone lives;
        // the extra nautical mile covers the rounding.
        let lat = String(format: "%.2f", c.latitude), lon = String(format: "%.2f", c.longitude)
        let nm = Int((metres / Units.metresPerNauticalMile).rounded(.up)) + 1
        return try ADSBFeed.parse(try await http.get(url(lat, lon, nm)))
    }
}

/// Tries each provider in order, resting any that fail and never exceeding a daily allowance.
actor ProviderChain {
    /// UserDefaults is documented as thread-safe but not annotated so.
    struct QuotaStore: @unchecked Sendable { var defaults: UserDefaults }

    struct Link {
        var provider: AircraftProvider
        var dailyLimit: Int?
        var failures = 0
        var restUntil = Date.distantPast
        var windowStart = Date.distantPast
        var used = 0

        init(_ provider: AircraftProvider, dailyLimit: Int? = nil) {
            self.provider = provider
            self.dailyLimit = dailyLimit
        }
    }

    private var links: [Link]
    private let quota: QuotaStore?

    init(_ links: [Link], quota: QuotaStore? = nil) {
        self.links = links
        self.quota = quota
        for i in self.links.indices {
            guard let saved = quota?.defaults.array(forKey: "quota.\(links[i].provider.name)") as? [Double], saved.count == 2 else { continue }
            self.links[i].windowStart = Date(timeIntervalSince1970: saved[0])
            self.links[i].used = Int(saved[1])
        }
    }

    static func standard() -> ProviderChain {
        // The fallback stays below adsb.lol's 500/day so other software on the network keeps some headroom.
        ProviderChain([Link(CommunityFeed.adsbFi()), Link(CommunityFeed.adsbLol(), dailyLimit: 400)], quota: QuotaStore(defaults: .standard))
    }

    func fetch(around c: Coordinate, radius: Double, now: Date = Date()) async throws -> SkyReport {
        var lastError: Error = FeedError.noProviderAvailable
        for i in links.indices where links[i].restUntil <= now && consumeAllowance(i, now) {
            do {
                let list = try await links[i].provider.aircraft(around: c, radius: radius)
                links[i].failures = 0
                return SkyReport(aircraft: list, source: links[i].provider.name, date: Date())
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                rest(i, after: error, now)
            }
        }
        throw lastError
    }

    private func consumeAllowance(_ i: Int, _ now: Date) -> Bool {
        guard let limit = links[i].dailyLimit else { return true }
        if now.timeIntervalSince(links[i].windowStart) >= 86_400 { links[i].windowStart = now; links[i].used = 0 }
        guard links[i].used < limit else { return false }
        links[i].used += 1
        quota?.defaults.set([links[i].windowStart.timeIntervalSince1970, Double(links[i].used)], forKey: "quota.\(links[i].provider.name)")
        return true
    }

    private func rest(_ i: Int, after error: Error, _ now: Date) {
        switch error {
        case FeedError.offline:
            // Lost connectivity simply retries on the normal schedule.
            if links[i].dailyLimit != nil { links[i].used = max(0, links[i].used - 1) }   // it never reached them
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
