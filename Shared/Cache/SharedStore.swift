import Foundation

/// What the app hands to the widget extension through the App Group.
struct SkySnapshot: Codable, Sendable {
    var date: Date
    var center: Coordinate
    var placeName: String
    var radius: TrackingRadius
    var units: UnitSystem
    var theme: ThemeID
    var isDemo: Bool
    var source: String
    var aircraft: [Aircraft]
    var featuredID: String?
    var routes: [String: FlightRoute]

    /// Beyond this, positions are history rather than "overhead right now".
    static let staleAfter: TimeInterval = 20 * 60
    func isStale(at now: Date) -> Bool { !isDemo && now.timeIntervalSince(date) > Self.staleAfter }

    var featured: Aircraft? { aircraft.first { $0.id == featuredID } ?? aircraft.first }
    func airline(of a: Aircraft) -> String? { isDemo ? DemoSky.airline(for: a) : FlightIdentity(a).airline }
}

enum SharedStore {
    static var groupIdentifier: String? { Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String }

    static var fileURL: URL? {
        guard let id = groupIdentifier else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)?.appendingPathComponent("sky.json")
    }

    @discardableResult
    static func save(_ s: SkySnapshot, to url: URL? = fileURL) -> Bool {
        guard let url, let d = try? JSONEncoder().encode(s) else { return false }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? d.write(to: url, options: .atomic)) != nil
    }

    static func load(from url: URL? = fileURL) -> SkySnapshot? {
        guard let url, let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SkySnapshot.self, from: d)
    }
}
