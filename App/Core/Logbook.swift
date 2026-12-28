import Foundation

struct LogEntry: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var registration: String?
    var typeCode: String?
    var model: String?
    var title: String
    var airline: String?
    var firstSeen: Date
    var lastSeen: Date
    var visits = 1
    var closestMetres: Double
    var highestFeet: Int?
    var fastestKnots: Double?
    var year: String?
    var military = false
}

/// Every aircraft that has passed within range, kept on this Mac.
@MainActor
final class Logbook: ObservableObject {
    @Published private(set) var entries: [String: LogEntry] = [:]
    /// Leaving for this long makes the next appearance a new visit.
    static let visitGap: TimeInterval = 3600
    private static let limit = 20_000
    private let url: URL?
    private var lastSave = Date.distantPast

    init(url: URL? = Logbook.defaultURL) {
        self.url = url
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            let list = try JSONDecoder().decode([LogEntry].self, from: Data(contentsOf: url))
            entries = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        } catch {
            // Keep an unreadable log aside instead of writing over someone's history.
            try? FileManager.default.moveItem(at: url, to: url.deletingPathExtension().appendingPathExtension("damaged-\(Int(Date().timeIntervalSince1970)).json"))
        }
    }

    nonisolated static var defaultURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("Overhead/logbook.json")
    }

    func record(_ sky: [Aircraft], from observer: Coordinate, now: Date = Date()) {
        var next = entries
        for a in sky where !a.id.hasPrefix("demo-") && !a.id.hasPrefix("~") && !a.usesPrivacyAddress {
            let d = a.distance(from: observer), who = FlightIdentity(a)
            guard var e = next[a.id] else {
                next[a.id] = LogEntry(id: a.id, registration: a.registration, typeCode: a.typeCode, model: a.modelName, title: who.title, airline: who.airline,
                                      firstSeen: now, lastSeen: now, closestMetres: d, highestFeet: a.altitudeFeet, fastestKnots: a.groundSpeedKnots,
                                      year: a.year, military: a.isMilitary)
                continue
            }
            if now.timeIntervalSince(e.lastSeen) > Self.visitGap { e.visits += 1 }
            e.lastSeen = now
            e.title = who.title
            e.airline = who.airline ?? e.airline
            e.registration = a.registration ?? e.registration
            e.typeCode = a.typeCode ?? e.typeCode
            e.model = a.modelName ?? e.model
            e.year = a.year ?? e.year
            e.military = e.military || a.isMilitary
            e.closestMetres = min(e.closestMetres, d)
            e.highestFeet = [e.highestFeet, a.altitudeFeet].compactMap { $0 }.max()
            e.fastestKnots = [e.fastestKnots, a.groundSpeedKnots].compactMap { $0 }.max()
            next[a.id] = e
        }
        if next.count > Self.limit {
            next = Dictionary(uniqueKeysWithValues: next.sorted { $0.value.lastSeen > $1.value.lastSeen }.prefix(Self.limit).map { ($0.key, $0.value) })
        }
        entries = next
        if now.timeIntervalSince(lastSave) > 60 { save(); lastSave = now }
    }

    func erase() { entries = [:]; save() }

    func save() {
        guard let url, let d = try? JSONEncoder().encode(Array(entries.values)) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: url, options: .atomic)
    }

    struct Tally: Identifiable, Equatable { var name: String; var count: Int; var id: String { name } }

    func tally(_ key: (LogEntry) -> String?) -> [Tally] {
        Dictionary(grouping: entries.values.compactMap(key), by: { $0 }).map { Tally(name: $0.key, count: $0.value.count) }
            .sorted { ($1.count, $0.name) < ($0.count, $1.name) }
    }
}
